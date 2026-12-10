require 'rails_helper'

# Fork (#3617): links the fork signed in the old (Marshal) format keep working after the switch to JSON.
# rubocop:disable RSpec/DescribeClass
describe 'Legacy signed links of the fork' do
  # rubocop:enable RSpec/DescribeClass

  def binary_format_verifier(salt)
    ActiveSupport::MessageVerifier.new(Rails.application.key_generator.generate_key(salt.to_s), serializer: Marshal)
  end

  before { allow(Marshal).to receive(:load).and_call_original }

  it 'reads an unsubscribe link from a campaign email sent before the switch' do
    token = binary_format_verifier(:email_campaign_unsubscribe).generate({ r: 42, k: 'u' }, purpose: :email_unsubscribe)

    data = EmailCampaigns::Unsubscribe::Token.decode(EmailCampaigns::Unsubscribe::Token.wrap(token))

    expect(data[:r] || data['r']).to eq(42)
    expect(Marshal).not_to have_received(:load)
  end

  it 'reads a click link from a campaign email sent before the switch' do
    payload = { r: 7, u: 'https://example.com/a', k: 'c' }
    token = binary_format_verifier(:email_campaign_tracking).generate(payload, purpose: :email_click)

    data = EmailCampaigns::Tracking::Token.decode_click(EmailCampaigns::Tracking::Token.wrap(token))

    expect(data[:u] || data['u']).to eq('https://example.com/a')
  end

  it 'reads a public booking token signed before the switch' do
    payload = { 'p' => 1, 'n' => 'Ana', 'e' => 'ana@example.com', 's' => '2026-12-11T10:00:00Z' }
    token = binary_format_verifier(Crm::Calendar::PublicBookingService::MESSAGE_VERIFIER_PURPOSE).generate(payload, expires_in: 1.hour)

    expect(Crm::Calendar::PublicBookingService.verify_token!(token)).to eq(payload)
  end

  it 'still rejects an old-format link that carries an object, without loading it' do
    token = binary_format_verifier(:email_campaign_unsubscribe).generate(1..2, purpose: :email_unsubscribe)

    expect { EmailCampaigns::Unsubscribe::Token.decode(EmailCampaigns::Unsubscribe::Token.wrap(token)) }
      .to raise_error(RuntimeError, 'Unsupported serialization format')
    expect(Marshal).not_to have_received(:load)
  end

  it 'writes new links in JSON' do
    token = EmailCampaigns::Unsubscribe::Token.verifier.generate({ r: 1, k: 'u' }, purpose: :email_unsubscribe)

    expect(Rails.application.message_verifier(:email_campaign_unsubscribe).verified(token, purpose: :email_unsubscribe))
      .to eq({ 'r' => 1, 'k' => 'u' })
  end
end
