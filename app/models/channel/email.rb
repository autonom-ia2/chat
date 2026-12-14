# == Schema Information
#
# Table name: channel_email
#
#  id                        :bigint           not null, primary key
#  calendar_enabled          :boolean          default(FALSE), not null
#  calendar_identity         :string
#  calendar_scope_granted    :boolean          default(FALSE), not null
#  calendar_shared           :boolean          default(FALSE), not null
#  email                     :string           not null
#  forward_to_email          :string           not null
#  imap_address              :string           default("")
#  imap_authentication       :string           default("plain")
#  imap_enable_ssl           :boolean          default(TRUE)
#  imap_enabled              :boolean          default(FALSE)
#  imap_login                :string           default("")
#  imap_password             :string           default("")
#  imap_port                 :integer          default(0)
#  provider                  :string
#  provider_config           :jsonb
#  smtp_address              :string           default("")
#  smtp_authentication       :string           default("login")
#  smtp_domain               :string           default("")
#  smtp_enable_ssl_tls       :boolean          default(FALSE)
#  smtp_enable_starttls_auto :boolean          default(TRUE)
#  smtp_enabled              :boolean          default(FALSE)
#  smtp_login                :string           default("")
#  smtp_openssl_verify_mode  :string           default("none")
#  smtp_password             :string           default("")
#  smtp_port                 :integer          default(0)
#  verified_for_sending      :boolean          default(FALSE), not null
#  created_at                :datetime         not null
#  updated_at                :datetime         not null
#  account_id                :integer          not null
#
# Indexes
#
#  idx_channel_email_calendar_enabled       (account_id,calendar_enabled)
#  index_channel_email_on_email             (email) UNIQUE
#  index_channel_email_on_forward_to_email  (forward_to_email) UNIQUE
#

class Channel::Email < ApplicationRecord
  include Channelable
  include Reauthorizable

  AUTHORIZATION_ERROR_THRESHOLD = 10
  # #3794 (D14): até onde a leitura volta depois de uma queda longa. 90 dias (Rodrigo, 14/12: "recuperar desde 30/10"); a
  # rodada continua cortada em 500 e-mails novos, e a próxima segue do mesmo ponto.
  DIAS_MAXIMOS_DE_LEITURA = 90

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  if Chatwoot.encryption_configured?
    encrypts :imap_password
    encrypts :smtp_password
  end

  self.table_name = 'channel_email'
  EDITABLE_ATTRS = [:email, :imap_enabled, :imap_login, :imap_password, :imap_address, :imap_port, :imap_enable_ssl, :imap_authentication,
                    :smtp_enabled, :smtp_login, :smtp_password, :smtp_address, :smtp_port, :smtp_domain, :smtp_enable_starttls_auto,
                    :smtp_enable_ssl_tls, :smtp_openssl_verify_mode, :smtp_authentication, :provider, :verified_for_sending].freeze

  validates :email, uniqueness: true
  validates :forward_to_email, uniqueness: true

  before_validation :ensure_forward_to_email, on: :create
  # #3715 — salvar outro servidor ou outra senha de saída apaga o aviso de envio recusado; o próximo envio confere.
  after_update_commit :envio_ok!, if: :mudou_o_envio?

  def name
    'Email'
  end

  def microsoft?
    provider == 'microsoft'
  end

  def google?
    provider == 'google'
  end

  def legacy_google?
    imap_enabled && imap_address == 'imap.gmail.com'
  end

  def calendar_enabled?
    calendar_enabled == true
  end

  # True when several agents share this mailbox (e.g. one comercial@ for the whole
  # sales team). Then booking availability is computed PER AGENT from CRM meetings
  # instead of this mailbox's free/busy, which would be everyone's union.
  def calendar_shared?
    calendar_shared == true
  end

  def calendar_scope_granted?
    calendar_scope_granted == true
  end

  def can_enable_calendar?
    microsoft? || google?
  end

  def calendar_provider
    return 'microsoft' if microsoft?
    return 'google' if google?

    nil
  end

  def calendar_organizer_email
    calendar_identity.presence || email
  end

  # #3794 — queda que não volta sozinha: marca na hora, com o motivo (Imap::QuedaDaConexao), sem esperar o contador.
  def queda!(motivo)
    ::Redis::Alfred.set(motivo_da_queda_key, motivo)
    prompt_reauthorization!
  end

  # #3793 PR 7 (D4) — a caixa acabou de parar (pelo motivo ou pelo contador): quem pode resolver recebe o aviso urgente
  # do Guia (conversa, sino e push), uma vez por queda. Falha no aviso não impede a marca.
  def prompt_reauthorization!
    caiu = !reauthorization_required?
    ::Redis::Alfred.set(queda_avisada_key, Time.current.to_i, ex: 1.year.to_i) if caiu
    super
    avisar_a_queda if caiu
  end

  # #3794 — a caixa que parou antes de o aviso do Guia existir (ou cuja marca veio de outro caminho) recebe o aviso uma
  # vez, pelo vigia de cada minuto (Inboxes::FetchImapEmailInboxesJob), com o passo do motivo dela (#motivo_da_queda).
  def avisar_queda_pendente!
    return unless reauthorization_required?
    return unless ::Redis::Alfred.set(queda_avisada_key, Time.current.to_i, nx: true, ex: 1.year.to_i)

    # O aviso que falhou solta a trava: o vigia tenta de novo no minuto seguinte.
    ::Redis::Alfred.delete(queda_avisada_key) unless avisar_a_queda
  end

  # #3793 PR 7 (q1) — a leitura falhou de um jeito que volta sozinho (provedor fora, rede, limite de conexões). Guarda só
  # a primeira vez; a leitura boa (conexao_ok!) apaga. A tela mostra o aviso âmbar quando dura 15 minutos. A lista de
  # caixas fica no cache do navegador: a marca nova e a apagada renovam a chave do cache, para a tela saber.
  def instavel!
    invalidate_inbox_cache if ::Redis::Alfred.set(instavel_key, Time.current.to_i, nx: true, ex: 7.days.to_i)
  end

  def instavel_desde
    marca = ::Redis::Alfred.get(instavel_key)
    Time.zone.at(marca.to_i) if marca.present?
  end

  # A caixa de senha marcada pelo contador antigo (antes do #3798), sem motivo guardado, parou por login recusado: era
  # o único jeito de ela somar. Com o motivo, ganha o aviso com "Colocar a senha nova", o mesmo cartão na tela e o
  # reteste de 15 min, que a desmarca sozinho se a senha voltar a passar (#3794).
  def motivo_da_queda
    return unless reauthorization_required?

    ::Redis::Alfred.get(motivo_da_queda_key).presence || ('login_recusado' if provider.blank?)
  end

  # #3715 — o servidor de saída recusou a senha salva (Email::SendOnEmailService). A leitura continua: só as respostas
  # não saem, por isso não é a marca de reconectar (ela pararia a leitura). Uma vez por queda, com o aviso urgente do
  # Guia; um envio que passa, ou salvar outro servidor ou outra senha de saída, apaga. A leitura que volta não apaga.
  def envio_recusado!
    return unless ::Redis::Alfred.set(envio_recusado_key, Time.current.to_i, nx: true, ex: 30.days.to_i)

    invalidate_inbox_cache
    avisar_a_queda('envio_recusado')
  end

  def envio_recusado?
    ::Redis::Alfred.get(envio_recusado_key).present?
  end

  def envio_ok!
    invalidate_inbox_cache if ::Redis::Alfred.delete(envio_recusado_key).to_i.positive?
  end

  # O que a tela mostra: a queda da leitura vem antes, porque nada chega; sem ela, a resposta que não sai. A marca é
  # só da caixa de senha: conectada pelo Google ou pela Microsoft depois, ela não envia pelo SMTP informado.
  def motivo_do_aviso
    motivo_da_queda || ('envio_recusado' if provider.blank? && envio_recusado?)
  end

  # #3794 — `acesso_revogado` (invalid_grant) só derruba na segunda vez seguida, em até 10 min: a primeira pode ser a
  # corrida com a rotação do refresh token da Microsoft, que o envio pelo Graph grava fora do lock da leitura.
  def queda_confirmada?(motivo)
    return true unless motivo == 'acesso_revogado'

    !::Redis::Alfred.set(primeira_recusa_key, 1, nx: true, ex: 10.minutes.to_i)
  end

  # #3794 — a caixa de senha recusada é testada de novo a cada 15 min; true quando é hora de testar.
  def retestar_login?
    provider.blank? && motivo_da_queda == 'login_recusado' &&
      ::Redis::Alfred.set(format(::Redis::Alfred::EMAIL_RETESTE_DO_LOGIN, channel_id: id), 1, nx: true, ex: 15.minutes.to_i).present?
  end

  # #3794 — a leitura funcionou: as falhas que ficaram para trás não somam com as próximas. Só o contador desta caixa;
  # a marca de reconectar e o cache da conta ficam como estão (o Reauthorizable é de todos os canais). A marca da última
  # leitura só avança quando a rodada leu tudo: cortada no teto de mensagens, a próxima continua do mesmo dia.
  def conexao_ok!(leu_tudo: true)
    ::Redis::Alfred.delete(authorization_error_count_key) if authorization_error_count.positive?
    ::Redis::Alfred.delete(primeira_recusa_key)
    invalidate_inbox_cache if ::Redis::Alfred.delete(instavel_key).to_i.positive?
    ::Redis::Alfred.set(ultima_leitura_key, Time.current.to_i, ex: 1.year.to_i) if leu_tudo
  end

  # #3794 (D14) — quantos dias a leitura volta: desde a última leitura completa, para não perder o que chegou durante
  # uma queda. Sem a marca (a caixa parou antes de ela existir, em 12/12), desde o último e-mail que chegou na caixa.
  # Caixa nova, sem e-mail: 1 dia, como sempre foi.
  def dias_para_ler
    marca = ::Redis::Alfred.get(ultima_leitura_key).presence&.to_i || ultimo_email_recebido_em
    return 1 if marca.blank?

    ((Time.zone.today - Time.zone.at(marca).to_date).to_i + 1).clamp(1, DIAS_MAXIMOS_DE_LEITURA)
  end

  def reauthorized!
    ::Redis::Alfred.delete(motivo_da_queda_key)
    ::Redis::Alfred.delete(queda_avisada_key)
    ::Redis::Alfred.delete(instavel_key)
    super
  end

  # #3793 PR 7 (q8, q9) — o dia em que vence o segredo da chave da Microsoft da conta, para a tela avisar antes e dizer
  # "venceu em" depois. O Google não tem vencimento no app interno.
  def chave_da_conta
    return unless microsoft?

    AccountEmailOauthApp.find_by(account_id: account_id, provider: 'microsoft')
  end

  def calendar_provider_label
    return I18n.t('crm.providers.teams') if microsoft?
    return I18n.t('crm.providers.google_meet') if google?

    nil
  end

  private

  def avisar_a_queda(motivo = motivo_da_queda)
    return if inbox.blank?

    ::Autonomia::Guide::Entrega.new(account).email_parado!(inbox, motivo)
    true
  rescue StandardError => e
    Rails.logger.error("[EMAIL] aviso da queda falhou channel_id=#{id}: #{e.class}: #{e.message.to_s[0, 200]}")
    false
  end

  def mudou_o_envio?
    saved_changes.keys.any? { |campo| campo.start_with?('smtp_') }
  end

  def envio_recusado_key
    format(::Redis::Alfred::EMAIL_ENVIO_RECUSADO, channel_id: id)
  end

  def instavel_key
    format(::Redis::Alfred::EMAIL_INSTAVEL_DESDE, channel_id: id)
  end

  def ultima_leitura_key
    format(::Redis::Alfred::EMAIL_ULTIMA_LEITURA, channel_id: id)
  end

  def primeira_recusa_key
    format(::Redis::Alfred::EMAIL_PRIMEIRA_RECUSA, channel_id: id)
  end

  def motivo_da_queda_key
    format(::Redis::Alfred::EMAIL_MOTIVO_DA_QUEDA, channel_id: id)
  end

  def queda_avisada_key
    format(::Redis::Alfred::EMAIL_QUEDA_AVISADA, channel_id: id)
  end

  # Sem escopo padrão (o ORDER BY do Message), só o maior created_at dos e-mails que chegaram.
  def ultimo_email_recebido_em
    return if inbox.blank?

    Message.unscoped.where(inbox_id: inbox.id, message_type: :incoming).maximum(:created_at)&.to_i
  end

  def ensure_forward_to_email
    self.forward_to_email ||= "#{SecureRandom.hex}@#{account.inbound_email_domain}"
  end
end
