module Channelable
  extend ActiveSupport::Concern

  # #3726 — credenciais guardadas no canal não saem quando ele vira JSON (as_json/to_json/serializable_hash). Colunas de
  # segredo dos tipos de canal e chaves de segredo do provider_config; o resto do canal sai como antes. Credencial nova
  # num canal entra aqui (a coluna também fica fora do histórico de auditoria do Enterprise, que usa esta lista).
  SENSITIVE_ATTRIBUTES = %w[
    secret hmac_token access_token refresh_token imap_password smtp_password line_channel_secret line_channel_token
    page_access_token user_access_token auth_token api_key_sid api_key_secret bot_token business_management_token
    twitter_access_token twitter_access_token_secret
  ].freeze
  SENSITIVE_PROVIDER_CONFIG_KEYS = %w[
    api_key api_secret client_secret app_secret access_token refresh_token webhook_verify_token webhook_token verification_pin
    callback_password
  ].freeze

  included do
    validates :account_id, presence: true
    belongs_to :account
    has_one :inbox, as: :channel, dependent: :destroy_async, touch: true
    after_update :create_audit_log_entry
  end

  def create_audit_log_entry; end

  def serializable_hash(options = nil)
    hash = super.except(*SENSITIVE_ATTRIBUTES)
    hash['provider_config'] = hash['provider_config'].except(*SENSITIVE_PROVIDER_CONFIG_KEYS) if hash['provider_config'].is_a?(Hash)
    hash
  end
end

Channelable.prepend_mod_with('Channelable')
