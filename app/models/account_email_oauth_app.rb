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

  def segredo_vence_em_data
    Date.iso8601(segredo_vence_em) if segredo_vence_em.present?
  rescue Date::Error
    nil
  end

  private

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
