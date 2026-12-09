require 'rails_helper'

# #3530 — o que a ponte faz com os eventos da Realtime: a despedida que falha encerra, e a fala do cliente não é silêncio.
describe Waha::Ligacoes::Ia::EventosDaRealtime do
  let(:ponte) do
    Class.new do
      include Waha::Ligacoes::Ia::EventosDaRealtime

      attr_reader :enviadas

      def initialize
        @saida = Waha::Ligacoes::Ia::Saida.new
        @chamadas = []
        @enviadas = []
        @ultima_atividade = 0
      end

      def estado(nome) = instance_variable_get(nome)

      private

      def relogio = 0

      def enviar_ia(mensagem)
        @enviadas << mensagem
      end
    end.new
  end

  it 'a despedida recusada pela OpenAI (failed) encerra a ligação, em vez de deixar a sessão aberta' do
    ponte.send(:despedir!)

    ponte.send(:tratar, { 'type' => 'response.done', 'response' => { 'status' => 'failed', 'metadata' => { 'despedida' => 'sim' } } })

    expect(ponte.estado(:@encerrar)).to be(true)
  end

  it 'a pergunta do silêncio que termina depois de a despedida ser pedida não encerra antes da despedida' do
    ponte.send(:despedir!)

    ponte.send(:tratar, { 'type' => 'response.done', 'response' => { 'status' => 'failed' } })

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
    ponte.send(:tratar, { 'type' => 'response.done', 'response' => { 'status' => 'failed' } })

    expect(ponte.estado(:@encerrar)).to be_falsey
  end

  it 'enquanto o cliente fala, a ponte sabe; quando ele para, deixa de saber' do
    ponte.send(:tratar, { 'type' => 'input_audio_buffer.speech_started' })
    expect(ponte.estado(:@cliente_falando)).to be(true)

    ponte.send(:tratar, { 'type' => 'input_audio_buffer.speech_stopped' })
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

    expect(ponte.enviadas.size).to eq(1)
  end

  it 'o cliente falando há mais de 10 s sem pausa não é silêncio: ninguém fala por cima dele' do
    ponte.send(:tratar, { 'type' => 'input_audio_buffer.speech_started' })

    uma_volta_do_vigia

    expect(ponte.enviadas).to be_empty
  end

  it 'o cliente falou por cima da despedida: a conversa continua' do
    ponte.send(:despedir!)

    ponte.send(:tratar, { 'type' => 'input_audio_buffer.speech_started' })
    ponte.send(:tratar, { 'type' => 'response.done', 'response' => { 'status' => 'cancelled' } })

    expect(ponte.estado(:@encerrar)).to be(false)
  end
end
