require 'rails_helper'

RSpec.describe 'WAHA status webhook (#3419)', type: :request do
  let(:segredo) { 'segredo-de-teste' }
  let(:now_ms) { (Time.current.to_f * 1000).to_i }
  let(:path) { '/webhooks/waha_status' }
  let(:reason) { { event: 'TemporaryBan', code: 102, expireSeconds: 3600, Raw: { jid: '5511900000001@s.whatsapp.net' } } }
  let(:body) do
    { id: "evt_#{SecureRandom.hex(8)}", timestamp: now_ms, event: 'session.status', session: '5511900000001',
      me: { id: '5511900000001@c.us' }, payload: { status: 'FAILED', data: { reason: reason } } }.to_json
  end

  around { |example| with_modified_env(WAHA_STATUS_WEBHOOK_HMAC_KEY: segredo) { example.run } }

  def post_signed(payload, assinatura = OpenSSL::HMAC.hexdigest('SHA512', segredo, payload))
    post path, params: payload, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Webhook-Hmac' => assinatura }
  end

  it 'enfileira a sessão, o estado e só os campos do motivo: nada de JID' do
    expect { post_signed(body) }
      .to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
      .with('5511900000001', 'FAILED', { 'event' => 'TemporaryBan', 'code' => 102, 'expireSeconds' => 3600 }, kind_of(Integer))
    expect(response).to have_http_status(:ok)
  end

  it 'lê o motivo também em payload.reason, e o evento sem motivo segue sem ele' do
    no_topo = JSON.parse(body).merge('payload' => { 'status' => 'FAILED', 'reason' => { 'event' => 'ClientOutdated' } }).to_json
    expect { post_signed(no_topo) }
      .to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob).with('5511900000001', 'FAILED', { 'event' => 'ClientOutdated' }, kind_of(Integer))

    voltou = JSON.parse(body).merge('id' => 'evt_voltou', 'payload' => { 'status' => 'WORKING' }).to_json
    expect { post_signed(voltou) }
      .to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob).with('5511900000001', 'WORKING', nil, kind_of(Integer))
  end

  it 'aplica o evento repetido uma vez só' do
    post_signed(body)

    expect { post_signed(body) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:ok)
  end

  it 'ignora outros eventos' do
    outro = JSON.parse(body).merge('event' => 'message').to_json

    expect { post_signed(outro) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:ok)
  end

  it 'recusa assinatura errada, evento velho e painel sem o segredo configurado' do
    expect { post_signed(body, 'errada') }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:unauthorized)

    velho = JSON.parse(body).merge('timestamp' => now_ms - 6.minutes.in_milliseconds).to_json
    expect { post_signed(velho) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:bad_request)

    with_modified_env(WAHA_STATUS_WEBHOOK_HMAC_KEY: nil) do
      expect { post_signed(body) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
