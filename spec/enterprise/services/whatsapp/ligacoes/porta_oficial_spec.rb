require 'rails_helper'

# #3759 — a porta oficial: o "motor" da agente de voz nas caixas da API oficial do WhatsApp.
describe Whatsapp::Ligacoes::PortaOficial do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, validate_provider_config: false, sync_templates: false)
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:oferta) { "v=0\r\na=setup:actpass\r\n" }
  let(:resposta) { "v=0\r\na=setup:active\r\n" }
  let!(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :whatsapp, direction: :incoming,
                  status: 'ringing', provider_call_id: 'wacid.1', meta: { 'sdp_offer' => oferta })
  end
  let(:provider_service) { instance_double(Whatsapp::Providers::WhatsappCloudService) }
  let(:base) { 'http://porta:8090' }
  let(:segredo_da_api) { 'segredo-da-api-de-teste-com-32-caracteres' }
  let(:segredo_do_audio) { 'segredo-do-audio-de-teste-com-32-caracteres' }
  let(:porta) { described_class.new(inbox) }

  around do |example|
    with_modified_env(PORTA_OFICIAL_URL: base, PORTA_OFICIAL_API_SEGREDO: segredo_da_api,
                      PORTA_OFICIAL_AUDIO_SEGREDO: segredo_do_audio) { example.run }
  end

  # #3759: a saúde da porta mora no Redis, que não é limpo entre os exemplos; a porta que caiu aqui não vaza para os outros.
  after { Redis::Alfred.delete(Whatsapp::Ligacoes::SaudeDaPorta::CHAVE) }

  before do
    allow(channel).to receive(:provider_service).and_return(provider_service)
    allow(inbox).to receive(:channel).and_return(channel)
    stub_const("#{described_class}::ESPERA_ENTRE_CONSULTAS", 0)
  end

  def perna(status)
    { status: 200, body: { id: 'wacid.1', status: status }.to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  describe '#aceitar' do
    before do
      allow(provider_service).to receive_messages(pre_accept_call: true, accept_call: true)
      stub_request(:post, "#{base}/pernas")
        .with(body: { id: 'wacid.1', oferta: oferta, gravar: true }.to_json, headers: { 'Authorization' => "Bearer #{segredo_da_api}" })
        .to_return(status: 201, body: { id: 'wacid.1', resposta: resposta }.to_json)
    end

    it 'entrega a resposta da porta no pre_accept e só manda o accept com a mídia conectada' do
      stub_request(:get, "#{base}/pernas/wacid.1").to_return(perna('ringing'), perna('in_progress'))

      expect(porta.aceitar('wacid.1')).to be(true)

      expect(provider_service).to have_received(:pre_accept_call).with('wacid.1', resposta).ordered
      expect(provider_service).to have_received(:accept_call).with('wacid.1', resposta).ordered
      expect(a_request(:get, "#{base}/pernas/wacid.1")).to have_been_made.twice
    end

    it 'sem mídia, não manda o accept, larga a perna e avisa o atendimento' do
      stub_request(:get, "#{base}/pernas/wacid.1").to_return(perna('failed'))
      apagar = stub_request(:delete, "#{base}/pernas/wacid.1").to_return(perna('failed'))

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)

      expect(provider_service).not_to have_received(:accept_call)
      expect(apagar).to have_been_requested
    end

    it 'o accept que falha não larga a perna: a Meta pode ter atendido, e o atendimento pergunta à porta' do
      stub_request(:get, "#{base}/pernas/wacid.1").to_return(perna('in_progress'))
      allow(provider_service).to receive(:accept_call).and_raise(Net::ReadTimeout)
      apagar = stub_request(:delete, "#{base}/pernas/wacid.1")

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::Erro) { |erro| expect(erro).not_to be_a(described_class::NaoAtendeu) }
      expect(apagar).not_to have_been_requested
      expect(porta.ligacao('wacid.1')).to include('status' => 'in_progress')
    end

    it 'a Meta que recusa o accept (4xx): larga a perna e diz que ninguém atendeu' do
      stub_request(:get, "#{base}/pernas/wacid.1").to_return(perna('in_progress'))
      allow(provider_service).to receive_messages(accept_call: false, ultimo_status_da_meta: 400)
      apagar = stub_request(:delete, "#{base}/pernas/wacid.1").to_return(status: 404)

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)
      expect(apagar).to have_been_requested
    end

    it 'a Meta com erro do lado dela no accept (5xx) pode ter atendido: a perna fica, e o atendimento pergunta à porta' do
      stub_request(:get, "#{base}/pernas/wacid.1").to_return(perna('in_progress'))
      allow(provider_service).to receive_messages(accept_call: false, ultimo_status_da_meta: 503)
      apagar = stub_request(:delete, "#{base}/pernas/wacid.1")

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::Erro) { |erro| expect(erro).not_to be_a(described_class::NaoAtendeu) }
      expect(apagar).not_to have_been_requested
    end

    it 'a porta fora do ar: nem pre_accept nem accept, e diz que ninguém atendeu' do
      stub_request(:any, %r{\Ahttp://porta:8090/}).to_raise(Errno::ECONNREFUSED)

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)
      expect(provider_service).not_to have_received(:pre_accept_call)
      expect(provider_service).not_to have_received(:accept_call)
      # #3759: a ligação que a porta não atendeu já é o sinal: as próximas tocam para a equipe.
      expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(false)
    end

    it 'a porta que responde com erro dela (5xx) também fica fora; a Meta que recusa, não' do
      stub_request(:post, "#{base}/pernas").to_return(status: 502, body: '')
      stub_request(:delete, "#{base}/pernas/wacid.1")

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)
      expect(Whatsapp::Ligacoes::SaudeDaPorta.estado).to include('fora' => true, 'motivo' => 'http_502')
    end

    it 'a Meta que recusa o pre_accept também larga a perna' do
      allow(provider_service).to receive_messages(pre_accept_call: false, ultimo_status_da_meta: 400)
      apagar = stub_request(:delete, "#{base}/pernas/wacid.1").to_return(status: 404)

      expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)
      expect(apagar).to have_been_requested
    end
  end

  it '#encerrar desliga na Meta e larga a perna, mesmo com a Meta recusando' do
    allow(provider_service).to receive_messages(terminate_call: false, ultimo_status_da_meta: 400)
    apagar = stub_request(:delete, "#{base}/pernas/wacid.1").to_return(perna('completed'))

    expect { porta.encerrar('wacid.1') }.to raise_error(described_class::Erro)
    expect(provider_service).to have_received(:terminate_call).with('wacid.1')
    expect(apagar).to have_been_requested
  end

  it '#ligacao devolve nil quando a porta não conhece mais a perna' do
    stub_request(:get, "#{base}/pernas/wacid.1").to_return(status: 404, body: { erro: 'nao_encontrada' }.to_json)

    expect(porta.ligacao('wacid.1')).to be_nil
  end

  it '#ligacao sem resposta da porta é Timeout, como no motor' do
    stub_request(:get, "#{base}/pernas/wacid.1").to_timeout

    expect { porta.ligacao('wacid.1') }.to raise_error(Waha::Client::Timeout)
    # #3759: o prazo cheio sem resposta prova a porta parada.
    expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(false)
  end

  # #3759: perto do fim do prazo da ligação sobra meio segundo; estourar esse resto não derruba a porta para todos.
  it 'o tempo que estoura num prazo curto não derruba a porta' do
    stub_request(:get, "#{base}/pernas/wacid.1").to_timeout

    expect { porta.send(:pedir, Net::HTTP::Get, '/pernas/wacid.1', prazo: 0.5) }.to raise_error(Waha::Client::Timeout)
    expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(true)
  end

  it '#endereco_do_audio assina o token com o segredo do áudio da porta' do
    endereco = URI.parse(porta.endereco_do_audio('wacid.1'))
    token = URI.decode_www_form(endereco.query).to_h['token']
    payload, assinatura = token.split('.')

    expect(endereco.to_s).to start_with('ws://porta:8090/audio?token=')
    expect(JSON.parse(Base64.urlsafe_decode64(payload))).to include('v' => 1, 's' => 'porta-oficial', 'c' => 'wacid.1')
    expect(Base64.urlsafe_decode64(assinatura)).to eq(OpenSSL::HMAC.digest('SHA256', segredo_do_audio, payload))
  end

  it 'com "Gravar as ligações" desligada na caixa, a porta não grava a ligação da agente' do
    call.update!(recording_enabled: false)
    criar = stub_request(:post, "#{base}/pernas").with(body: hash_including('gravar' => false)).to_return(status: 503, body: '{}')
    stub_request(:delete, "#{base}/pernas/wacid.1").to_return(status: 404)

    expect { porta.aceitar('wacid.1') }.to raise_error(described_class::NaoAtendeu)
    expect(criar).to have_been_requested
  end

  describe '.atende?' do
    before do
      account.enable_features!('channel_voice', described_class::FLAG)
      channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'calling_enabled' => true))
    end

    it 'com a porta configurada, a flag e as ligações da caixa ligadas' do
      expect(described_class.atende?(call.reload)).to be(true)
    end

    it 'não sem a flag da conta' do
      account.disable_features!(described_class::FLAG)

      expect(described_class.atende?(call.reload)).to be(false)
    end

    it 'não com o segredo curto' do
      with_modified_env(PORTA_OFICIAL_API_SEGREDO: 'curto') { expect(described_class.atende?(call.reload)).to be(false) }
    end

    it 'não na ligação WAHA' do
      call.update!(provider: :waha)

      expect(described_class.atende?(call.reload)).to be(false)
    end

    # #3759: fora do ar, a ligação toca para a equipe.
    it 'não com a porta fora do ar' do
      Whatsapp::Ligacoes::SaudeDaPorta.caiu!('timeout')

      expect(described_class.atende?(call.reload)).to be(false)
    end
  end

  describe '#saude' do
    it 'devolve o que a porta diz de si, e a falha dela não derruba a porta na hora' do
      stub_request(:get, "#{base}/saude").to_return(status: 200, body: { ok: true, pernas: 0 }.to_json)
      expect(described_class.new(nil).saude).to include('ok' => true)

      stub_request(:get, "#{base}/saude").to_raise(Errno::ECONNREFUSED)
      expect { described_class.new(nil).saude }.to raise_error(described_class::Erro)
      expect(Whatsapp::Ligacoes::SaudeDaPorta.no_ar?).to be(true)
    end
  end
end
