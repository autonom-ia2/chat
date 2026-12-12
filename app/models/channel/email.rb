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
  # #3794 (D14): até onde a leitura volta depois de uma queda longa.
  DIAS_MAXIMOS_DE_LEITURA = 30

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

  def motivo_da_queda
    ::Redis::Alfred.get(motivo_da_queda_key) if reauthorization_required?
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
    ::Redis::Alfred.set(ultima_leitura_key, Time.current.to_i, ex: 1.year.to_i) if leu_tudo
  end

  # #3794 (D14) — quantos dias a leitura volta: desde a última leitura completa, para não perder o que chegou durante
  # uma queda. Sem marca (caixa nova ou antes deste conserto), 1 dia, como sempre foi.
  def dias_para_ler
    marca = ::Redis::Alfred.get(ultima_leitura_key)
    return 1 if marca.blank?

    ((Time.zone.today - Time.zone.at(marca.to_i).to_date).to_i + 1).clamp(1, DIAS_MAXIMOS_DE_LEITURA)
  end

  def reauthorized!
    ::Redis::Alfred.delete(motivo_da_queda_key)
    super
  end

  def calendar_provider_label
    return I18n.t('crm.providers.teams') if microsoft?
    return I18n.t('crm.providers.google_meet') if google?

    nil
  end

  private

  def ultima_leitura_key
    format(::Redis::Alfred::EMAIL_ULTIMA_LEITURA, channel_id: id)
  end

  def primeira_recusa_key
    format(::Redis::Alfred::EMAIL_PRIMEIRA_RECUSA, channel_id: id)
  end

  def motivo_da_queda_key
    format(::Redis::Alfred::EMAIL_MOTIVO_DA_QUEDA, channel_id: id)
  end

  def ensure_forward_to_email
    self.forward_to_email ||= "#{SecureRandom.hex}@#{account.inbound_email_domain}"
  end
end
