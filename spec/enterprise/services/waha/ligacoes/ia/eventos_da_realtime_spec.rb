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

      def terminar(motivo)
        @fim = motivo if @fim.nil?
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

  # #3606 V1/P3 — o crédito acaba no meio da ligação: a OpenAI manda `error` (ou falha a resposta) e a agente ficaria
  # muda. A ligação termina como "sem crédito", e o fim ruim leva o cliente para o WhatsApp e avisa a equipe.
  it 'o erro de crédito da OpenAI termina a ligação como sem crédito' do
    ponte.send(:tratar, { 'type' => 'error', 'error' => { 'type' => 'insufficient_quota', 'code' => 'insufficient_quota' } })

    expect(ponte.estado(:@fim)).to eq(:sem_credito)
  end

  it 'a resposta que falha por crédito também termina como sem crédito' do
    falhou = { 'status' => 'failed', 'status_details' => { 'error' => { 'code' => 'insufficient_quota' } } }

    ponte.send(:tratar, { 'type' => 'response.done', 'response' => falhou })

    expect(ponte.estado(:@fim)).to eq(:sem_credito)
  end

  it 'um erro comum da Realtime (um truncate fora de hora) vai ao log e a conversa segue' do
    allow(Rails.logger).to receive(:warn)

    ponte.send(:tratar, { 'type' => 'error', 'error' => { 'type' => 'invalid_request_error', 'code' => 'item_truncate_invalid' } })

    expect(ponte.estado(:@fim)).to be_nil
    expect(Rails.logger).to have_received(:warn).with(include('item_truncate_invalid'))
  end

  # #3606 V6 — "sem som" é a ligação em que nada do cliente foi transcrito: a ponte guarda se ele falou.
  it 'a fala do cliente transcrita marca que ele falou; a transcrição vazia (ruído) não marca' do
    allow(ponte).to receive(:fala)
    allow(ponte).to receive(:custo)

    ponte.send(:tratar, { 'type' => 'conversation.item.input_audio_transcription.completed', 'transcript' => '  ' })
    expect(ponte.estado(:@cliente_falou)).to be_falsey

    ponte.send(:tratar, { 'type' => 'conversation.item.input_audio_transcription.completed', 'transcript' => 'Alô?' })
    expect(ponte.estado(:@cliente_falou)).to be(true)
  end
end
