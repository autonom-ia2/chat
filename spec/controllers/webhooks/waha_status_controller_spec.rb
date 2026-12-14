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

  before { create(:channel_api, additional_attributes: { 'provider' => 'waha', 'session' => '5511900000001' }) }

  def alheias
    Redis::Alfred.get("waha_status:sessoes_alheias:#{Date.current.iso8601}").to_i
  end

  def evento_da(sessao)
    JSON.parse(body).merge('id' => "evt_#{SecureRandom.hex(8)}", 'session' => sessao).to_json
  end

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

  it 'não deixa o corpo virar params do Rails, que iriam para o log com o número' do
    post_signed(body)

    expect(controller.params.to_unsafe_h.keys).to contain_exactly('controller', 'action')
  end

  it 'descarta, só contando, a sessão que não é de caixa WAHA nossa' do
    expect { post_signed(evento_da('5511988887777')) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:ok)

    expect { post_signed(evento_da('5511988886666')) }.to change { alheias }.by(1)
  end

  context 'with a sessão do WhatsApp Híbrido no mesmo motor' do
    let(:canal) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let!(:conexao) do
      WhatsappHybrid::Connection.create!(account: canal.account, inbox: canal.inbox, session_name: 'hybrid-5511900000001',
                                         webhook_secret: 'segredo-do-hibrido')
    end

    it 'deixa o evento para o webhook do Híbrido: nada na fila, nada na conexão, só o contador' do
      antes = conexao.reload.attributes

      expect { post_signed(evento_da('hybrid-5511900000001')) }
        .to change { alheias }.by(1)
        .and not_have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
        .and not_have_enqueued_job(WhatsappHybrid::WebhookEventJob)
      expect(conexao.reload.attributes).to eq(antes)
    end

    it 'e o webhook do Híbrido segue igual, com a caixa comum do mesmo número de fora' do
      do_hibrido = JSON.parse(evento_da('hybrid-5511900000001')).to_json
      assinatura = OpenSSL::HMAC.hexdigest('SHA512', 'segredo-do-hibrido', do_hibrido)
      cabecalhos = { 'CONTENT_TYPE' => 'application/json', 'X-Webhook-Hmac' => assinatura }

      expect { post "/webhooks/whatsapp_hybrid/#{conexao.public_id}", params: do_hibrido, headers: cabecalhos }
        .to have_enqueued_job(WhatsappHybrid::WebhookEventJob).and not_have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    end

    # #3748: em coexistência a oficial não tem Calling; a ligação da caixa oficial vem pela sessão do Híbrido.
    it 'segue a ligação e a gravação da sessão do Híbrido pelo caminho das ligações, sem contar como alheia' do
      ligacao = JSON.parse(evento_da('hybrid-5511900000001'))
                    .merge('event' => 'call.status', 'payload' => { 'id' => 'C9', 'from' => '5511900000002@c.us', 'status' => 'ringing' })
      gravacao = ligacao.merge('id' => "evt_#{SecureRandom.hex(8)}", 'event' => 'call.recording',
                               'payload' => { 'id' => 'C9', 'partial' => false })

      expect { post_signed(ligacao.to_json) }
        .to have_enqueued_job(Waha::Ligacoes::StatusJob)
        .with('hybrid-5511900000001', { 'id' => 'C9', 'from' => '5511900000002@c.us', 'status' => 'ringing' })
        .and(not_change { alheias })
      expect { post_signed(gravacao.to_json) }
        .to have_enqueued_job(Waha::Ligacoes::GravacaoJob).with('hybrid-5511900000001', { 'id' => 'C9', 'partial' => false })
    end
  end

  it 'aplica o evento repetido uma vez só' do
    post_signed(body)

    expect { post_signed(body) }.not_to have_enqueued_job(Waha::Conexoes::EstadoDaSessaoJob)
    expect(response).to have_http_status(:ok)
  end

  it 'enfileira o estado da ligação (#3502) só com os campos da ligação' do
    ligacao = JSON.parse(body).merge('event' => 'call.status', 'payload' => {
                                       'id' => 'C1', 'from' => '5511900000002@c.us', 'status' => 'ringing', 'isVideo' => false,
                                       'isGroup' => false, 'protocol' => 'c2y-calls-1', 'providerReason' => 'x'
                                     }).to_json

    expect { post_signed(ligacao) }.to have_enqueued_job(Waha::Ligacoes::StatusJob)
      .with('5511900000001', { 'id' => 'C1', 'from' => '5511900000002@c.us', 'status' => 'ringing', 'isVideo' => false, 'isGroup' => false })
    expect(response).to have_http_status(:ok)
  end

  it 'enfileira a gravação pronta da ligação (#3508) sem o número de quem ligou' do
    gravacao = JSON.parse(body).merge('event' => 'call.recording', 'payload' => {
                                        'id' => 'C1', 'from' => '5511900000002@c.us', 'partial' => false, 'sha256' => 'a' * 64,
                                        'bytes' => 1024, 'durationSeconds' => 192, 'overdue' => false
                                      }).to_json

    expect { post_signed(gravacao) }.to have_enqueued_job(Waha::Ligacoes::GravacaoJob)
      .with('5511900000001', { 'id' => 'C1', 'partial' => false, 'sha256' => 'a' * 64, 'bytes' => 1024, 'durationSeconds' => 192,
                               'overdue' => false })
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
