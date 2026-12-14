require 'rails_helper'

RSpec.describe Whatsapp::Ligacoes::PedidoDaMetaJob do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
  end
  let(:settings_url) { 'https://graph.facebook.com/v22.0/123456789/settings' }
  let(:headers) { { 'Content-Type' => 'application/json' } }
  let(:retry_at) { 5.minutes.ago.iso8601 }

  before do
    account.enable_features!('channel_voice')
    channel.update!(provider_config: channel.provider_config.merge('calling_enabled' => false),
                    calling_request: { 'status' => 'no_answer', 'attempt' => 1, 'retry_at' => retry_at })
    allow(Whatsapp::WebhookSetupService).to receive(:new)
      .and_return(instance_double(Whatsapp::WebhookSetupService, register_callback: true))
  end

  it 'pede de novo e liga as ligações quando a Meta libera' do
    stub_request(:post, settings_url).to_return(status: 200, headers: headers, body: '{}')

    described_class.perform_now(channel.id, 2, retry_at)

    expect(channel.reload.calling_request['status']).to eq('enabled')
    expect(channel.voice_enabled?).to be(true)
  end

  it 'marca a próxima tentativa quando a nova também falha por algo passageiro' do
    stub_request(:post, settings_url).to_return(status: 503, headers: headers, body: '{}')

    expect { described_class.perform_now(channel.id, 2, retry_at) }
      .to have_enqueued_job(described_class).with(channel.id, 3, kind_of(String))
    expect(channel.reload.calling_request).to include('status' => 'no_answer', 'attempt' => 2)
  end

  it 'guarda a recusa definitiva da nova tentativa e para' do
    stub_request(:post, settings_url).to_return(status: 400, headers: headers, body: { error: { code: 100 } }.to_json)

    expect { described_class.perform_now(channel.id, 2, retry_at) }.not_to have_enqueued_job(described_class)
    expect(channel.reload.calling_request).to include('status' => 'refused', 'attempt' => 2)
  end

  it 'não pede quando alguém já pediu de novo ou desligou no meio do caminho' do
    channel.update!(calling_request: {})

    described_class.perform_now(channel.id, 2, retry_at)

    expect(a_request(:post, settings_url)).not_to have_been_made
  end

  it 'esquece o pedido quando a caixa deixou de poder ter ligações' do
    account.disable_features!('channel_voice')

    described_class.perform_now(channel.id, 2, retry_at)

    expect(a_request(:post, settings_url)).not_to have_been_made
    expect(channel.reload.calling_request).to eq({})
  end

  it 'não faz nada quando o canal não existe mais' do
    expect { described_class.perform_now(0, 2, retry_at) }.not_to raise_error
  end
end
