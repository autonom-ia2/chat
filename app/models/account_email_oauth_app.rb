# == Schema Information
#
# Table name: account_email_oauth_apps
#
#  id            :bigint           not null, primary key
#  client_secret :text
#  provider      :string           not null
#  redirect_uri  :string
#  settings      :jsonb            not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  client_id     :text
#
# Indexes
#
#  index_account_email_oauth_apps_on_account_id_and_provider  (account_id,provider) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#

# Credenciais do app OAuth (Azure/Google) que o cliente cadastra POR CONTA.
# Quando a conta não tem o seu próprio app, o resolver cai no app global
# (super admin) — é o modelo híbrido: simplicidade do global + visão por conta.
class AccountEmailOauthApp < ApplicationRecord
  belongs_to :account

  PROVIDERS = %w[microsoft google].freeze
  # Tenant do Microsoft Identity: GUID do diretório, domínio verificado ou os
  # literais do Identity Platform. Whitelist de formato — o valor entra em URL
  # (login.microsoftonline.com/<tenant>/...), então nada fora disso passa.
  TENANT_ID_FORMAT = /\A(?:common|organizations|consumers|\h{8}-\h{4}-\h{4}-\h{4}-\h{12}|[a-z0-9][a-z0-9.-]*\.[a-z]{2,})\z/i

  # Apps single-tenant (AADSTS50194 no /common) cadastram o tenant aqui;
  # vazio = /common (apps multi-tenant), comportamento original.
  store_accessor :settings, :tenant_id
  # D11 (#3793): o dia em que o segredo da Microsoft vence (AAAA-MM-DD), escolhido por quem cola a chave. A Microsoft só
  # informa a validade com uma permissão de aplicativo que não pedimos. Vazio = não se sabe, e não há lembrete.
  store_accessor :settings, :segredo_vence_em
  # true quando a pessoa disse "Não sei" e a data é a estimativa de 6 meses (o prazo que o Azure sugere).
  store_accessor :settings, :segredo_vence_estimado

  validates :provider, presence: true, inclusion: { in: PROVIDERS }
  validates :provider, uniqueness: { scope: :account_id }
  # id e secret andam juntos — evita app parcial que misturaria com o global.
  validates :client_id, presence: true
  validates :client_secret, presence: true
  validates :tenant_id, format: { with: TENANT_ID_FORMAT }, allow_blank: true
  validate :data_de_vencimento_valida
  before_update :marcar_caixas_da_chave_antiga, if: -> { client_id_changed? && client_id_was.present? }
  after_commit :religar_caixas_paradas, on: %i[create update], if: -> { saved_change_to_client_secret? || saved_change_to_client_id? }
  # #3793 PR 7 (q8): o vencimento da chave aparece na lista de caixas, que fica no cache do navegador.
  after_commit :renovar_cache_das_caixas, if: :saved_change_to_settings?

  # Secret nunca em texto puro quando a instância tem criptografia configurada
  # (mesmo padrão de Channel::Email#imap_password).
  encrypts :client_secret if Chatwoot.encryption_configured?

  # Guarda sempre AAAA-MM-DD: o lembrete compara o texto no banco, e o ISO 8601 também aceita 20281212 ou 2028-W50-1.
  def segredo_vence_em=(valor)
    super(data_normalizada(valor))
  end

  def segredo_vence_estimado=(valor)
    super(ActiveModel::Type::Boolean.new.cast(valor) || false)
  end

  def segredo_vence_estimado?
    segredo_vence_estimado == true
  end

  # #3793: as caixas OAuth do provedor que entraram com a chave. As de antes de a caixa guardar a chave
  # (sem oauth_client_id) contam como da chave atual: o app global está vazio, então só a chave da conta as conectou.
  def self.caixas_da_chave(account, provider, client_id)
    return Channel::Email.none if client_id.blank?

    caixas_oauth(account, provider).where("COALESCE(provider_config ->> 'oauth_client_id', :id) = :id", id: client_id)
  end

  # Os nomes das caixas da chave (até 5), para o aviso da troca dizer quais param de receber.
  def self.nomes_das_caixas(caixas)
    Inbox.where(channel_type: 'Channel::Email', channel_id: caixas.select(:id)).order(:name).limit(5).pluck(:name)
  end

  # #3794: a caixa sem access_token guardado, mas com o refresh_token, também é da chave (a leitura renova o token).
  def self.caixas_oauth(account, provider)
    Channel::Email.where(account_id: account.id, provider: provider)
                  .where("provider_config ->> 'access_token' IS NOT NULL OR provider_config ->> 'refresh_token' IS NOT NULL")
  end

  def segredo_vence_em_data
    Date.iso8601(segredo_vence_em) if segredo_vence_em.present?
  rescue Date::Error
    nil
  end

  private

  # #3793 PR 7 (r1): a caixa que parou porque o provedor recusou a chave volta a ler com o segredo novo, sem entrar de
  # novo: o login dela continua valendo no mesmo app. Com outro app (ID novo), o login era do app antigo, e a caixa passa
  # a pedir para entrar de novo. Se o provedor recusar também a chave nova, a próxima leitura marca de novo.
  def religar_caixas_paradas
    outro_app = saved_change_to_client_id?
    self.class.caixas_oauth(account, provider).find_each do |canal|
      next unless canal.motivo_da_queda == 'chave_recusada'

      outro_app ? canal.queda!('acesso_revogado') : canal.reauthorized!
    end
  end

  def renovar_cache_das_caixas
    account.update_cache_key('inbox')
  end

  # #3793: na troca da chave, as caixas de antes de a caixa guardar a chave ficam marcadas com a chave antiga (na mesma
  # transação), para não contarem como da chave nova, que ainda precisa da conferida.
  def marcar_caixas_da_chave_antiga
    self.class.caixas_oauth(account, provider).where("provider_config ->> 'oauth_client_id' IS NULL").find_each do |canal|
      canal.update!(provider_config: canal.provider_config.merge('oauth_client_id' => client_id_was))
    end
  end

  def data_normalizada(valor)
    Date.iso8601(valor.to_s).iso8601
  rescue Date::Error
    valor.presence
  end

  def data_de_vencimento_valida
    return if segredo_vence_em.blank? || segredo_vence_em_data

    errors.add(:segredo_vence_em, :invalid)
  end
end
