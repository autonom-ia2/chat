require 'rails_helper'

# #3659 — a saudação na voz do GPT-Live é um clipe: gravado uma vez por agente, numa sessão curta, e guardado.
describe Waha::Ligacoes::Ia::SaudacaoGravada do
  let(:agent) { Struct.new(:account_id, :id, :name, :config).new(3, 7, 'Bia', {}) }
  let(:guardado) { {} }
  let(:conexoes) { [] }
  let(:voz) { Base64.strict_encode64(([2000] * 1600).pack('s<*')) }
  let(:silencio) { Base64.strict_encode64("\x00".b * 3200) }
  # O Live começa, fica um instante calado, diz a saudação (1 s) e cala de vez.
  let(:sessao_que_grava) { o_live_diz(10) }

  def o_live_diz(pedacos_de_fala)
    [{ 'type' => 'session.started' }, { 'type' => 'session.output_audio.delta', 'delta' => silencio },
     *Array.new(pedacos_de_fala) { { 'type' => 'session.output_audio.delta', 'delta' => voz } },
     *Array.new(25) { { 'type' => 'session.output_audio.delta', 'delta' => silencio } }]
  end

  before do
    allow(Crm::Ai::ApiBaseGuard).to receive(:validate!).and_return('https://api.openai.com')
    allow(Redis::Alfred).to receive(:get) { |onde| guardado[onde] }
    allow(Redis::Alfred).to receive(:setex) { |onde, valor, _vale| guardado[onde] = valor }
  end

  # A conexão com o Live: guarda o que foi mandado e entrega os eventos dados.
  def o_live_manda(eventos)
    fabrica = Class.new do
      attr_reader :enviadas

      def initialize(eventos)
        @eventos = eventos.dup
        @enviadas = []
      end

      def enviar_json(mensagem)
        @enviadas << mensagem
      end

      def ler
        @eventos.shift
      end

      def fechar; end
    end
    allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir) { fabrica.new(eventos).tap { |conexao| conexoes << conexao } }
  end

  def gravada(texto = 'Oi! Aqui é a Bia.', sotaque: Autonomia::Agents::Voz::Sotaque.para(agent))
    described_class.new(agent: agent, chave: { api_key: 'chave-de-teste' }, texto: texto, sotaque: sotaque)
  end

  it 'grava a saudação na voz do agente, sem o silêncio do começo e do fim, e conta os segundos da sessão' do
    o_live_manda(sessao_que_grava)
    saudacao = gravada

    clipe = saudacao.audio

    # 100 ms de colchão + 1 s de fala + 200 ms de silêncio no fim, a 16 kHz.
    expect(clipe.bytesize).to eq(41_600)
    expect(saudacao.segundos).to be >= 0
    pedido = conexoes.sole.enviadas.first
    expect(pedido[:type]).to eq('session.start')
    expect(pedido.dig(:session, :audio, :output, :voice)).to eq('bossa')
    expect(pedido.dig(:session, :input, 0, :content, 0, :text)).to include('Oi! Aqui é a Bia.')
    expect(pedido.dig(:session, :instructions)).to include('Você é Bia', 'sotaque paulistano da capital')
  end

  it 'a segunda ligação usa o clipe guardado: não abre sessão nem cobra' do
    o_live_manda(sessao_que_grava)
    primeiro = gravada.audio
    outra = gravada

    expect(outra.audio).to eq(primeiro)
    expect(outra.segundos).to be_nil
    expect(conexoes.size).to eq(1)
  end

  it 'mudou o texto da saudação: grava outro clipe' do
    o_live_manda(sessao_que_grava)
    gravada.audio

    gravada('Olá! Bia falando.').audio

    expect(conexoes.size).to eq(2)
    expect(guardado.size).to eq(2)
  end

  # O clipe é da conta e do agente, e muda com a voz e o sotaque: a saudação não sai num jeito e a conversa em outro.
  it 'a chave do clipe leva a conta e o agente, e muda com a voz e com o sotaque' do
    o_live_manda(sessao_que_grava)
    gravada.audio
    agent.config = { 'calls' => { 'sotaque' => { 'modo' => 'escolher', 'escolhido' => 'salvador' } } }
    gravada.audio
    agent.config = { 'voice' => 'masculina' }
    gravada.audio

    expect(guardado.keys).to all(start_with('voz:saudacao:3:7:'))
    expect(guardado.size).to eq(3)
  end

  # #3662 — no modo do DDD o sotaque é o da ligação: cada região tem o clipe dela, gravado na primeira ligação de lá.
  it 'pelo DDD de quem liga: a primeira ligação de cada região grava o clipe dela, e a seguinte de lá usa o guardado' do
    o_live_manda(sessao_que_grava)
    agent.config = { 'calls' => { 'sotaque' => { 'modo' => 'ddd' } } }
    do_sul = Autonomia::Agents::Voz::Sotaque.para(agent, Struct.new(:contact).new(Struct.new(:phone_number).new('+5551987654321')))
    da_bahia = Autonomia::Agents::Voz::Sotaque.para(agent, Struct.new(:contact).new(Struct.new(:phone_number).new('+5571987654321')))

    gravada(sotaque: do_sul).audio
    gravada(sotaque: da_bahia).audio
    outra_do_sul = gravada(sotaque: do_sul)

    expect(outra_do_sul.audio).to be_present
    expect(outra_do_sul.segundos).to be_nil
    expect(conexoes.size).to eq(2)
    expect(guardado.size).to eq(2)
    expect(conexoes.map { |conexao| conexao.enviadas.first.dig(:session, :instructions) })
      .to match([include('sotaque gaúcho urbano de Porto Alegre'), include('sotaque baiano de Salvador')])
  end

  it 'o Live recusou (sem crédito): sem clipe, nada guardado, e o motivo vai ao log sem a chave' do
    allow(Rails.logger).to receive(:warn)
    o_live_manda([{ 'type' => 'error', 'error' => { 'code' => 'insufficient_quota' } }])

    expect(gravada.audio).to be_nil
    expect(guardado).to be_empty
    expect(Rails.logger).to have_received(:warn).with(include('insufficient_quota'))
  end

  it 'o que saiu é curto demais para ser a saudação (um estalo): não é guardado, e a próxima ligação grava de novo' do
    o_live_manda(o_live_diz(2))

    expect(gravada.audio).to be_nil
    expect(gravada.audio).to be_nil
    expect(guardado).to be_empty
    expect(conexoes.size).to eq(2)
  end

  it 'o Live fechou no meio da fala: o clipe pela metade não é guardado' do
    o_live_manda(sessao_que_grava.first(3))

    expect(gravada.audio).to be_nil
    expect(guardado).to be_empty
  end

  it 'a conexão que não abre não derruba a ligação: sem clipe' do
    allow(Rails.logger).to receive(:warn)
    allow(Waha::Ligacoes::Ia::Conexao).to receive(:abrir).and_raise(IOError)

    expect(gravada.audio).to be_nil
  end
end
