require 'rails_helper'

# #3606 C4 — o cliente escreve no WhatsApp durante a ligação: a ponte entrega a mensagem ao motor de voz (na Realtime,
# um item da conversa) e, se ninguém está falando, a agente comenta o que chegou. Falando alguém, o item fica e ela usa
# na próxima fala.
describe Waha::Ligacoes::Ia::MensagensNaLigacao do
  let(:ligacao) { instance_double(Waha::Ligacoes::Ia::Ligacao) }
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
  let(:ponte) do
    Class.new do
      include Waha::Ligacoes::Ia::MensagensNaLigacao

      attr_writer :cliente_falando

      def initialize(ligacao, voz)
        @ligacao = ligacao
        @voz = voz
        @saida = Waha::Ligacoes::Ia::Saida.new
      end

      private

      def fora_do_laco = yield

      def para_a_voz = yield(@voz)
    end.new(ligacao, Waha::Ligacoes::Ia::MotorDeVoz::Realtime.new(conexao))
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

    expect(conexao.enviadas.first).to eq(type: 'conversation.item.create', item: item)
    expect(conexao.enviadas.last).to eq(Autonomia::Agents::Voz::Sessao.orientar(described_class::CHEGOU))
  end

  it 'com o cliente falando, o item entra sem pedir resposta (ninguém é cortado)' do
    allow(ligacao).to receive(:mensagens_novas).and_return([item])
    ponte.cliente_falando = true

    uma_volta

    expect(conexao.enviadas).to eq([{ type: 'conversation.item.create', item: item }])
  end

  it 'nada novo: não manda nada' do
    allow(ligacao).to receive(:mensagens_novas).and_return([])

    uma_volta

    expect(conexao.enviadas).to be_empty
  end

  it 'a consulta que falha não derruba a ligação' do
    allow(ligacao).to receive(:mensagens_novas).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect { uma_volta }.not_to raise_error
    expect(conexao.enviadas).to be_empty
  end
end
