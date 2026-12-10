require 'rails_helper'

# #3606 C4 — o cliente escreve no WhatsApp durante a ligação: a ponte põe a mensagem na conversa da Realtime e, se
# ninguém está falando, a agente comenta o que chegou. Falando alguém, o item fica e ela usa na próxima fala.
describe Waha::Ligacoes::Ia::MensagensNaLigacao do
  let(:ligacao) { instance_double(Waha::Ligacoes::Ia::Ligacao) }
  let(:ponte) do
    Class.new do
      include Waha::Ligacoes::Ia::MensagensNaLigacao

      attr_reader :enviadas
      attr_writer :cliente_falando

      def initialize(ligacao)
        @ligacao = ligacao
        @saida = Waha::Ligacoes::Ia::Saida.new
        @enviadas = []
      end

      private

      def fora_do_laco = yield

      def enviar_ia(mensagem)
        @enviadas << mensagem
      end
    end.new(ligacao)
  end
  let(:item) { { type: 'message', role: 'system', content: [{ type: 'input_text', text: 'O cliente mandou…' }] } }

  def uma_volta
    voltas = 0
    allow(ponte).to receive(:sleep) { (voltas += 1) > 1 ? raise(StopIteration) : nil }
    ponte.send(:vigiar_mensagens)
  end

  it 'com todos calados, o item entra e a agente é orientada a comentar o que chegou' do
    allow(ligacao).to receive(:mensagens_novas).and_return([item])

    uma_volta

    expect(ponte.enviadas.first).to eq(type: 'conversation.item.create', item: item)
    expect(ponte.enviadas.last).to eq(Autonomia::Agents::Voz::Sessao.orientar(described_class::CHEGOU))
  end

  it 'com o cliente falando, o item entra sem pedir resposta (ninguém é cortado)' do
    allow(ligacao).to receive(:mensagens_novas).and_return([item])
    ponte.cliente_falando = true

    uma_volta

    expect(ponte.enviadas).to eq([{ type: 'conversation.item.create', item: item }])
  end

  it 'nada novo: não manda nada' do
    allow(ligacao).to receive(:mensagens_novas).and_return([])

    uma_volta

    expect(ponte.enviadas).to be_empty
  end

  it 'a consulta que falha não derruba a ligação' do
    allow(ligacao).to receive(:mensagens_novas).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect { uma_volta }.not_to raise_error
    expect(ponte.enviadas).to be_empty
  end
end
