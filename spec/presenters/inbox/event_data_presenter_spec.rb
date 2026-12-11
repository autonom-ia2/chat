# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Inbox::EventDataPresenter do
  let(:account) { create(:account) }

  def payloads(inbox)
    presenter = described_class.new(inbox)
    [presenter.push_data, presenter.webhook_data].map(&:to_json)
  end

  def serialized_channels(inbox)
    payloads(inbox).map { |json| JSON.parse(json)['channel'] }
  end

  it 'leaves the WhatsApp credentials out and keeps the rest of the channel' do
    channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                                        validate_provider_config: false, business_management_token: 'bm-credential-3726')
    credentials = { 'api_key' => 'api-credential-3726', 'webhook_verify_token' => 'verify-credential-3726', 'app_secret' => 'app-credential-3726' }
    channel.update_columns(provider_config: channel.provider_config.merge(credentials)) # rubocop:disable Rails/SkipsModelValidations

    payloads(channel.reload.inbox).each { |json| expect(json).not_to include('credential-3726') }
    serialized_channels(channel.inbox).each do |serialized|
      expect(serialized).not_to have_key('business_management_token')
      expect(serialized['provider_config']).to include('phone_number_id' => '123456789', 'business_account_id' => '123456789')
      expect(serialized['provider_config']).not_to include('api_key', 'webhook_verify_token', 'app_secret')
    end
  end

  it 'leaves the API channel credentials out' do
    channel = create(:channel_api, account: account, secret: 'api-secret-3726')

    payloads(channel.inbox).each { |json| expect(json).not_to include(channel.hmac_token, 'api-secret-3726') }
    serialized_channels(channel.inbox).each do |serialized|
      expect(serialized).not_to include('hmac_token', 'secret')
      expect(serialized).to include('webhook_url' => 'http://example.com')
    end
  end

  it 'leaves the Twilio credentials out' do
    channel = create(:channel_twilio_sms, account: account)

    payloads(channel.inbox).each { |json| expect(json).not_to include(channel.auth_token) }
    serialized_channels(channel.inbox).each do |serialized|
      expect(serialized).not_to include('auth_token')
      expect(serialized).to include('account_sid' => channel.account_sid)
    end
  end

  it 'leaves the e-mail credentials out' do
    channel = create(:channel_email, :microsoft_email, account: account, smtp_password: 'smtp-credential-3726')

    payloads(channel.inbox).each { |json| expect(json).not_to include('smtp-credential-3726', channel.provider_config['access_token']) }
    serialized_channels(channel.inbox).each do |serialized|
      expect(serialized).not_to include('imap_password', 'smtp_password')
      expect(serialized['provider_config']).not_to include('access_token', 'refresh_token')
      expect(serialized).to include('email' => channel.email)
    end
  end
end
