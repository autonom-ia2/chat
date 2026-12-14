require 'rails_helper'

# #3759, item 1: o batimento da porta oficial, a cada minuto.
describe Whatsapp::Ligacoes::SaudeDaPortaJob do
  let(:base) { 'http://porta:8090' }
  let(:saude) { Whatsapp::Ligacoes::SaudeDaPorta }

  around do |example|
    with_modified_env(PORTA_OFICIAL_URL: base, PORTA_OFICIAL_API_SEGREDO: 'segredo-da-api-de-teste-com-32-caracteres',
                      PORTA_OFICIAL_AUDIO_SEGREDO: 'segredo-do-audio-de-teste-com-32-caracteres') { example.run }
  end

  after do
    Redis::Alfred.delete(saude::CHAVE)
    Redis::Alfred.delete(saude::RECURSOS)
  end

  def responder(corpo, status: 200)
    stub_request(:get, "#{base}/saude").to_return(status: status, body: corpo.to_json)
  end

  it 'a porta bem: um batimento bom' do
    responder({ ok: true, pernas: 0, parando: false })

    described_class.perform_now

    expect(saude.estado).to include('boas' => 1, 'falhas' => 0)
  end

  it 'guarda os recursos que a porta anuncia (#3890): com "listen" no ar, dá para ouvir; a porta antiga, sem a lista, não' do
    responder({ ok: true, pernas: 0, parando: false, recursos: ['listen'] })
    described_class.perform_now
    expect(saude.recursos).to eq(['listen'])
    expect(saude.ouve?).to be(true)

    responder({ ok: true, pernas: 0, parando: false })
    described_class.perform_now
    expect(saude.recursos).to eq([])
    expect(saude.ouve?).to be(false)
  end

  it 'parando, ok falso, erro HTTP ou sem resposta contam como falha, com o motivo' do
    responder({ ok: true, parando: true })
    described_class.perform_now
    expect(saude.estado).to include('falhas' => 1, 'motivo' => 'parando')

    responder({ ok: false })
    described_class.perform_now
    expect(saude.estado).to include('falhas' => 2, 'motivo' => 'nao_ok')

    responder({}, status: 503)
    described_class.perform_now
    expect(saude.estado).to include('fora' => true, 'motivo' => 'http_503')
  end

  it 'sem resposta: falha pelo tempo' do
    stub_request(:get, "#{base}/saude").to_timeout

    described_class.perform_now

    expect(saude.estado).to include('falhas' => 1, 'motivo' => 'timeout')
  end

  it 'sem a porta na instalação, não pergunta nada' do
    with_modified_env(PORTA_OFICIAL_URL: '') { described_class.perform_now }

    expect(saude.estado).to eq({})
  end
end
