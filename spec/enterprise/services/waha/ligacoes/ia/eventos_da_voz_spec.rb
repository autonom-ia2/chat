require 'rails_helper'
require 'async'

# #3530 — o que a ponte faz com os eventos do motor de voz (#3656: os da Realtime, traduzidos pelo MotorDeVoz::Realtime):
# a despedida que falha encerra, e a fala do cliente não é silêncio.
describe Waha::Ligacoes::Ia::EventosDaVoz do
  # A conexão com a OpenAI: guarda o que a ponte mandou.
  let(:conexao) do
    Class.new do
      attr_reader :enviadas

      def initialize = @enviadas = []

      def enviar_json(mensagem)
        @enviadas << mensagem
      end
    end.new
  end
  let(:voz) { Waha::Ligacoes::Ia::MotorDeVoz::Realtime.new(conexao) }
  let(:ponte) do
    Class.new do
      include Waha::Ligacoes::Ia::EventosDaVoz

      def initialize(voz)
        @voz = voz
        @saida = Waha::Ligacoes::Ia::Saida.new
        @ultima_atividade = 0
      end

      def estado(nome) = instance_variable_get(nome)

      private

      def relogio = 0

      def terminar(motivo)
        @fim = motivo if @fim.nil?
      end
    end.new(voz)
  end

  # Um evento da Realtime chega: o motor de voz traduz e a ponte trata.
  def chega(evento)
    voz.traduzir(evento).each { |traduzido| ponte.send(:tratar, *traduzido) }
  end

  it 'a despedida recusada pela OpenAI (failed) encerra a ligação, em vez de deixar a sessão aberta' do
    ponte.send(:despedir!)

    chega({ 'type' => 'response.done', 'response' => { 'status' => 'failed', 'metadata' => { 'despedida' => 'sim' } } })

    expect(ponte.estado(:@encerrar)).to be(true)
  end

  it 'a pergunta do silêncio que termina depois de a despedida ser pedida não encerra antes da despedida' do
    ponte.send(:despedir!)

    chega({ 'type' => 'response.done', 'response' => { 'status' => 'failed' } })

    expect(ponte.estado(:@encerrar)).to be_falsey
  end

  it 'a despedida que nunca termina (a OpenAI calou): passado o prazo, a ligação encerra mesmo assim' do
    ponte.send(:despedir!)
    ponte.instance_variable_set(:@despedir_desde, -(described_class::PRAZO_DA_DESPEDIDA + 1))
    voltas = 0
    allow(ponte).to receive(:sleep) { (voltas += 1) > 1 ? raise(StopIteration) : nil }

    ponte.send(:vigiar_silencio)

    expect(ponte.estado(:@encerrar)).to be(true)
  end

  it 'uma resposta comum que falha não encerra' do
    chega({ 'type' => 'response.done', 'response' => { 'status' => 'failed' } })

    expect(ponte.estado(:@encerrar)).to be_falsey
  end

  it 'enquanto o cliente fala, a ponte sabe; quando ele para, deixa de saber' do
    chega({ 'type' => 'input_audio_buffer.speech_started' })
    expect(ponte.estado(:@cliente_falando)).to be(true)

    chega({ 'type' => 'input_audio_buffer.speech_stopped' })
    expect(ponte.estado(:@cliente_falando)).to be(false)
  end

  # Uma volta do vigia: o segundo `sleep` para o laço (o `loop` encerra no StopIteration).
  def uma_volta_do_vigia
    voltas = 0
    allow(ponte).to receive(:sleep) { (voltas += 1) > 1 ? raise(StopIteration) : nil }
    ponte.instance_variable_set(:@ultima_atividade, -60)
    ponte.send(:vigiar_silencio)
  end

  it 'passados 10 s sem ninguém falar, pergunta se o cliente ainda está na ligação' do
    uma_volta_do_vigia

    expect(conexao.enviadas.size).to eq(1)
  end

  it 'o cliente falando há mais de 10 s sem pausa não é silêncio: ninguém fala por cima dele' do
    chega({ 'type' => 'input_audio_buffer.speech_started' })

    uma_volta_do_vigia

    expect(conexao.enviadas).to be_empty
  end

  it 'o cliente falou por cima da despedida: a conversa continua' do
    ponte.send(:despedir!)

    chega({ 'type' => 'input_audio_buffer.speech_started' })
    chega({ 'type' => 'response.done', 'response' => { 'status' => 'cancelled' } })

    expect(ponte.estado(:@encerrar)).to be(false)
  end

  # #3606 V1/P3 — o crédito acaba no meio da ligação: a OpenAI manda `error` (ou falha a resposta) e a agente ficaria
  # muda. A ligação termina como "sem crédito", e o fim ruim leva o cliente para o WhatsApp e avisa a equipe.
  it 'o erro de crédito da OpenAI termina a ligação como sem crédito' do
    chega({ 'type' => 'error', 'error' => { 'type' => 'insufficient_quota', 'code' => 'insufficient_quota' } })

    expect(ponte.estado(:@fim)).to eq(:sem_credito)
  end

  it 'a resposta que falha por crédito também termina como sem crédito' do
    falhou = { 'status' => 'failed', 'status_details' => { 'error' => { 'code' => 'insufficient_quota' } } }

    chega({ 'type' => 'response.done', 'response' => falhou })

    expect(ponte.estado(:@fim)).to eq(:sem_credito)
  end

  it 'um erro comum da Realtime (um truncate fora de hora) vai ao log e a conversa segue' do
    allow(Rails.logger).to receive(:warn)

    chega({ 'type' => 'error', 'error' => { 'type' => 'invalid_request_error', 'code' => 'item_truncate_invalid' } })

    expect(ponte.estado(:@fim)).to be_nil
    expect(Rails.logger).to have_received(:warn).with(include('item_truncate_invalid'))
  end

  # #3659 — no GPT-Live quem para de falar é o modelo: o motor de voz avisa que o cliente falou sem pedir o corte.
  it 'o cliente ouvido por um motor que não corta: a ponte sabe que ele falou, e a fila da agente não esvazia' do
    ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')

    ponte.send(:tratar, :comecou_a_falar, described_class::SEM_CORTAR)

    expect(ponte.estado(:@cliente_falou)).to be(true)
    expect(ponte.estado(:@saida)).to be_tocando
    expect(conexao.enviadas).to be_empty
  end

  # #3659 — no GPT-Live a agente segue falando enquanto a ferramenta roda: as ferramentas rodam ao lado da leitura.
  it 'as ferramentas de uma resposta marcada "sem esperar" rodam ao lado, e as saídas voltam ao motor de voz' do
    allow(ponte).to receive(:executar).and_return(['{"ok":true}', nil])
    chamadas = [{ nome: 'consultar_base', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas, sem_esperar: true }) }

    expect(conexao.enviadas.pluck(:type)).to eq(%w[conversation.item.create response.create])
  end

  # Como a conversa anda enquanto a ferramenta roda, o encerrar vale pelo que aconteceu até ela voltar.
  it 'sem esperar, o cliente que fala enquanto a ferramenta de encerrar roda desfaz o encerramento' do
    allow(ponte).to receive(:executar) do
      ponte.send(:tratar, :comecou_a_falar, described_class::SEM_CORTAR)
      ['{"ok":true}', :encerrar]
    end
    ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')
    chamadas = [{ nome: 'encerrar_ligacao', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas, sem_esperar: true }) }

    expect(ponte.estado(:@encerrar)).to be_falsey
    expect(ponte.estado(:@despedir)).to be_falsey
  end

  it 'sem esperar, a despedida dita enquanto a ferramenta de encerrar roda conta: a ponte não pede outra' do
    allow(ponte).to receive(:executar) do
      ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')
      ['{"ok":true}', :encerrar]
    end
    chamadas = [{ nome: 'encerrar_ligacao', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas, sem_esperar: true }) }

    expect(ponte.estado(:@encerrar)).to be(true)
    expect(conexao.enviadas.pluck(:type)).to eq(%w[conversation.item.create])
  end

  # #3606 V6 — "sem som" é a ligação em que a detecção de voz nunca ouviu o cliente. A transcrição não decide: ela pode
  # falhar ou atrasar numa ligação em que o cliente falou o tempo todo.
  it 'a detecção de voz ouviu o cliente: a ponte guarda que ele falou, mesmo sem transcrição' do
    expect(ponte.estado(:@cliente_falou)).to be_falsey

    chega({ 'type' => 'input_audio_buffer.speech_started' })

    expect(ponte.estado(:@cliente_falou)).to be(true)
  end
end
