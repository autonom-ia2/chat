# == Schema Information
#
# Table name: channel_api
#
#  id                    :bigint           not null, primary key
#  additional_attributes :jsonb
#  hmac_mandatory        :boolean          default(FALSE)
#  hmac_token            :string
#  identifier            :string
#  secret                :string
#  webhook_url           :string
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :integer          not null
#
# Indexes
#
#  index_channel_api_on_hmac_token  (hmac_token) UNIQUE
#  index_channel_api_on_identifier  (identifier) UNIQUE
#

class Channel::Api < ApplicationRecord
  include Channelable

  WHATSAPP_API_CAMPAIGN_CHANNEL_TYPE = 'whatsapp_api'.freeze
  WHATSAPP_API_CAMPAIGN_PROVIDER = 'waha'.freeze

  self.table_name = 'channel_api'
  EDITABLE_ATTRS = [:webhook_url, :hmac_mandatory, { additional_attributes: {} }].freeze

  has_secure_token :identifier
  has_secure_token :hmac_token
  include WebhookSecretable
  validate :ensure_valid_agent_reply_time_window
  validates :webhook_url, length: { maximum: Limits::URL_LENGTH_LIMIT }

  # Caixas provisionadas pelo conector WhatsApp API removem a sessão/app no motor
  # externo ao serem apagadas. Best-effort: nunca bloqueia a exclusão da caixa.
  # O provisionamento que falhou desfaz o lado remoto por conta própria (#2478): só ele sabe se a sessão nasceu ali.
  attr_accessor :skip_waha_remote_cleanup

  before_destroy :cleanup_waha_remote, if: -> { waha_provider? && !skip_waha_remote_cleanup }

  def name
    'API'
  end

  def whatsapp_api_campaign_channel?
    channel_additional_attributes['campaign_channel_type'] == WHATSAPP_API_CAMPAIGN_CHANNEL_TYPE
  end

  def whatsapp_api_provider
    channel_additional_attributes['whatsapp_api_provider']
  end

  def enable_whatsapp_api_campaigns!(provider: WHATSAPP_API_CAMPAIGN_PROVIDER)
    update!(
      additional_attributes: channel_additional_attributes.merge(
        'campaign_channel_type' => WHATSAPP_API_CAMPAIGN_CHANNEL_TYPE,
        'whatsapp_api_provider' => provider
      )
    )
  end

  def disable_whatsapp_api_campaigns!
    attrs = channel_additional_attributes.except('campaign_channel_type', 'whatsapp_api_provider')
    update!(additional_attributes: attrs)
  end

  def waha_provider?
    channel_additional_attributes['provider'] == 'waha'
  end

  # O que sai do motor quando a caixa é apagada. Levanta Waha::Client::Error quando o motor não responde à conferência: quem chama
  # tenta de novo depois (Waha::LimparCaixaApagadaJob), também com a caixa já apagada.
  def limpar_waha!(client)
    session = channel_additional_attributes['session']
    apps = waha_apps_to_remove(client)
    # Cada chamada isolada: falha ao remover um App NÃO impede remover os demais ou a sessão.
    apps&.each { |app| safe_waha_call { client.delete_app(app['id']) } }
    # Caixas duplicadas de antes do #2478 dividem a sessão: apagar uma não derruba o número das outras.
    return if session_shared?(session)

    safe_waha_call { client.delete_session(session) } if apps
    # O número sai do IP da Webshare (#1516). Sem a sessão conferida, só o registro desta conta.
    proxies = WhatsappProxy::Assignment.where(session_name: session)
    safe_waha_call { (apps ? proxies : proxies.where(account_id: account_id)).delete_all }
  end

  private

  # #3407 frente D: com o motor fora, a limpeza fica para depois, e o número não fica preso numa sessão sem caixa.
  def cleanup_waha_remote
    return true if channel_additional_attributes['session'].blank?

    limpar_waha!(Waha::Client.new)
    true
  rescue Waha::Client::Error => e
    Rails.logger.warn("[Waha] cleanup on destroy postponed for channel #{id}: #{e.class}")
    job = Waha::LimparCaixaApagadaJob.set(wait: Waha::LimparCaixaApagadaJob::ESPERA)
    job.perform_later(account_id, identifier, channel_additional_attributes)
    true
  rescue StandardError => e
    # Apagar a caixa nunca para por causa do motor.
    Rails.logger.warn("[Waha] cleanup on destroy failed for channel #{id}: #{e.class}")
    true
  end

  # #3349: só sai do motor o que é desta caixa. Configuração que não confere, ou motor sem resposta: nada é apagado lá.
  def waha_apps_to_remove(client)
    remote = Waha::Conexoes::SessaoDaCaixa.new(self, client: client, limite: {})
    return remote.apps_da_caixa unless remote.nao_confere?

    Rails.logger.warn("[Waha] cleanup on destroy skipped for channel #{id}: configuration mismatch")
    nil
  end

  def session_shared?(session)
    Channel::Api.joins(:inbox).where.not(id: id)
                .where("channel_api.additional_attributes ->> 'provider' = 'waha'")
                .exists?(["channel_api.additional_attributes ->> 'session' = ?", session])
  end

  def safe_waha_call
    yield
  rescue StandardError => e
    Rails.logger.warn("[Waha] cleanup on destroy failed for channel #{id}: #{e.class}")
    nil
  end

  def channel_additional_attributes
    (additional_attributes || {}).to_h
  end

  def ensure_valid_agent_reply_time_window
    return if channel_additional_attributes['agent_reply_time_window'].blank?
    return if channel_additional_attributes['agent_reply_time_window'].to_i.positive?

    errors.add(:agent_reply_time_window, 'agent_reply_time_window must be greater than 0')
  end
end
