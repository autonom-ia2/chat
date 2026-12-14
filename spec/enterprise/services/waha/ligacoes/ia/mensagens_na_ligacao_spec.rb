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
        @ultima_atividade = relogio
      end

      private

      def fora_do_laco = yield

      def para_a_voz = yield(@voz)

      def relogio = Time.current.to_f
    end.new(ligacao, voz)
  end
  let(:voz) { Waha::Ligacoes::Ia::MotorDeVoz::Realtime.new(conexao) }
  let(:item) { { type: 'message', role: 'system', content: [{ type: 'input_text', text: 'O cliente mandou…' }] } }
  let(:orientadas) { conexao.enviadas.select { |mensagem| mensagem[:type] == 'response.create' } }
  let(:itens_enviados) { conexao.enviadas.select { |mensagem| mensagem[:type] == 'conversation.item.create' } }

  before do
    freeze_time
    allow(ligacao).to receive(:entregas).and_return([])
    # A consulta acha mensagens só de texto (nada a abrir); o que chegou é o que a leitura devolve (`ler`).
    allow(ligacao).to receive(:mensagens_novas).and_return(novas)
  end

  def novas(a_abrir = nil) = Waha::Ligacoes::Ia::Ligacao::Novas.new(mensagens: [:mensagem], a_abrir: a_abrir)

  def sem_novas = Waha::Ligacoes::Ia::Ligacao::Novas.new(mensagens: [], a_abrir: nil)

  def chegada(quantas = 1, quando: Time.current)
    Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: Array.new(quantas) { item }, quantas: quantas, ultima_em: quando)
  end

  def nada
    Waha::Ligacoes::Ia::Ligacao::Chegada.new(itens: [], quantas: 0, ultima_em: nil)
  end

  # `n` voltas do vigia, cada uma A_CADA segundos depois da anterior.
  def voltas(quantas)
    feitas = 0
    allow(ponte).to receive(:sleep) do
      raise StopIteration if (feitas += 1) > quantas

      travel described_class::A_CADA.seconds
    end
    ponte.send(:vigiar_mensagens)
  end

  def orientacao(texto) = Autonomia::Agents::Voz::Sessao.orientar(texto)

  def novidade(texto, falar:) = Autonomia::Agents::Voz::EntregaNaLigacao::Novidade.new(texto: texto, falar: falar)

  it 'o item entra na hora, e o comentário espera o sossego: com todos calados, ela comenta o que chegou' do
    allow(ligacao).to receive(:ler).and_return(chegada, nada)

    voltas(1)
    expect(conexao.enviadas).to eq([{ type: 'conversation.item.create', item: item }])

    voltas(1)
    expect(orientadas).to eq([orientacao(described_class::CHEGOU)])
  end

  # #3642 M2: frente e verso da CNH viram um comentário só.
  it 'duas fotos seguidas: os dois itens entram e ela comenta o conjunto uma vez só' do
    allow(ligacao).to receive(:ler).and_return(chegada, chegada(quando: 2.seconds.from_now), nada, nada)

    voltas(4)

    expect(itens_enviados.size).to eq(2)
    expect(orientadas).to eq([orientacao(format(described_class::CHEGARAM, quantas: 2))])
  end

  # A leitura da frente levou mais que o sossego: o verso, que chegou nesse meio tempo, entra no mesmo comentário.
  it 'a foto que chega enquanto a anterior é lida entra no mesmo comentário' do
    allow(ligacao).to receive(:ler).and_return(chegada(quando: 4.seconds.ago), chegada(quando: 1.second.from_now), nada, nada)

    voltas(4)

    expect(orientadas).to eq([orientacao(format(described_class::CHEGARAM, quantas: 2))])
  end

  it 'quem manda sem parar ganha o comentário do que chegou no teto, sem esperar o fim' do
    chegadas = Array.new(10) { |i| chegada(quando: (2 * (i + 1)).seconds.from_now) }
    allow(ligacao).to receive(:ler).and_return(*chegadas)

    voltas(9)

    expect(orientadas.size).to eq(1)
    expect(orientadas.first[:response][:instructions]).to include('mensagens seguidas')
  end

  it 'com o cliente falando no fim da sequência, o item entra sem pedir resposta (ninguém é cortado)' do
    allow(ligacao).to receive(:ler).and_return(chegada, nada)
    ponte.cliente_falando = true

    voltas(2)

    expect(conexao.enviadas).to eq([{ type: 'conversation.item.create', item: item }])
  end

  it 'nada novo: não manda nada' do
    allow(ligacao).to receive(:ler).and_return(nada)

    voltas(2)

    expect(conexao.enviadas).to be_empty
  end

  it 'a consulta que falha não derruba a ligação' do
    allow(ligacao).to receive(:mensagens_novas).and_raise(ActiveRecord::ConnectionNotEstablished)
    allow(ligacao).to receive(:entregas).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect { voltas(2) }.not_to raise_error
    expect(conexao.enviadas).to be_empty
  end

  describe 'o que a agente mandou por escrito (#3642 M2)' do
    before { allow(ligacao).to receive(:ler).and_return(nada) }

    it 'o que só informa (chegou, foi visto) vira contexto, sem fala' do
      allow(ligacao).to receive(:entregas).and_return([novidade('já chegou', falar: false)], [])

      voltas(1)

      expect(orientadas).to be_empty
      expect(itens_enviados.sole[:item]).to eq(Autonomia::Agents::Voz::ChegouNaLigacao.sistema('já chegou'))
    end

    it 'o que dá outro caminho ao cliente vira fala quando todos estão calados' do
      allow(ligacao).to receive(:entregas).and_return([novidade('ainda não apareceu', falar: true)], [])

      voltas(1)

      expect(orientadas).to eq([orientacao('ainda não apareceu')])
    end

    it 'com o cliente falando, o mesmo aviso vira contexto para a próxima fala' do
      allow(ligacao).to receive(:entregas).and_return([novidade('ainda não apareceu', falar: true)], [])
      ponte.cliente_falando = true

      voltas(1)

      expect(orientadas).to be_empty
      expect(itens_enviados.size).to eq(1)
    end

    it 'uma fala por volta, no máximo: o comentário do que chegou vem primeiro e o aviso vira contexto' do
      allow(ligacao).to receive(:ler).and_return(chegada, nada)
      allow(ligacao).to receive(:entregas).and_return([], [novidade('não saiu', falar: true)])

      voltas(2)

      expect(orientadas).to eq([orientacao(described_class::CHEGOU)])
      expect(itens_enviados.last[:item]).to eq(Autonomia::Agents::Voz::ChegouNaLigacao.sistema('não saiu'))
    end
  end

  # #3711 — a leitura do documento leva até ~20 s: ela diz na hora que chegou e não deixa a linha calada enquanto lê.
  describe 'o que vai ser aberto (#3711)' do
    let(:voz) { instance_double(Waha::Ligacoes::Ia::MotorDeVoz::Live, orientar: nil, chegou: nil, esquecer_lembrete: nil) }
    let(:leitura) { Waha::Ligacoes::Ia::MensagensNaLigacao::Leitura }

    def esperas = ponte.send(:esperas)

    def contexto(texto) = Autonomia::Agents::Voz::ChegouNaLigacao.sistema(texto)

    it 'frente e verso: diz uma vez, antes da leitura, que chegou e vai ver; no comentário, não repete que chegou', :aggregate_failures do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('uma foto'), novas('uma foto'), sem_novas, sem_novas)
      chegadas = [chegada, chegada(quando: 2.seconds.from_now)]
      allow(ligacao).to receive(:ler) do
        # Antes da leitura, a fala já foi pedida.
        expect(voz).to have_received(:orientar).with(format(leitura::CHEGOU, o_que: 'uma foto'))
        chegadas.shift
      end

      voltas(4)

      expect(voz).to have_received(:orientar).with(format(leitura::CHEGOU, o_que: 'uma foto')).once
      expect(voz).to have_received(:orientar).with(described_class::VISTO).once
      expect(voz).to have_received(:orientar).twice
      expect(voz).to have_received(:chegou).with([contexto(format(leitura::CHEGANDO, o_que: 'uma foto'))]).twice
      # A leitura acabou: o lembrete que esperasse a vez na Realtime não toca depois do resultado.
      expect(voz).to have_received(:esquecer_lembrete).once
      expect(esperas).to be_empty
    end

    it 'com o cliente falando, só o contexto; a fala sai aos ~3,5 s de linha calada, e o verso não repete', :aggregate_failures do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('um arquivo'), novas('um arquivo'), sem_novas)
      ponte.cliente_falando = true
      primeira = true
      allow(ligacao).to receive(:ler) do
        if primeira
          primeira = false
          expect(ponte.send(:esperando_o_sistema?)).to be(true)
          ponte.send(:lembrar_a_espera)
          ponte.cliente_falando = false
          travel described_class::FALA_DEPOIS.seconds
          ponte.send(:lembrar_a_espera)
        end
        chegada
      end

      voltas(2)

      expect(voz).to have_received(:chegou).with([contexto(format(leitura::CHEGANDO, o_que: 'um arquivo'))]).twice
      expect(voz).not_to have_received(:orientar).with(format(leitura::CHEGOU, o_que: 'um arquivo'))
      expect(voz).to have_received(:orientar).with(leitura::ESPERA[0], lembrete: true).once
    end

    it 'a leitura que passa da janela: ela diz uma vez que está demorando um pouco, sem jargão' do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('uma foto'), sem_novas)
      allow(ligacao).to receive(:ler) do
        travel leitura::JANELA.seconds
        2.times { ponte.send(:lembrar_a_espera) }
        chegada
      end

      voltas(1)

      expect(voz).to have_received(:orientar).with(leitura::JANELA_PASSOU, lembrete: true).once
      expect(leitura::JANELA_PASSOU).to include('Sem falar em sistema, leitura')
    end

    it 'a frente leva 20 s para ser lida: o verso que chegou nesse meio tempo entra no comentário, sem ela pedir de novo' do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('uma foto'), novas('uma foto'), sem_novas, sem_novas)
      leituras = 0
      allow(ligacao).to receive(:ler) do
        expect(voz).not_to have_received(:orientar).with(described_class::VISTO)
        travel 20.seconds if (leituras += 1) == 1
        chegada
      end

      voltas(4)

      expect(leituras).to eq(2)
      expect(voz).to have_received(:orientar).with(described_class::VISTO).once
    end

    it 'com a agente falando a frase de espera, o comentário espera ela terminar em vez de se perder' do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('uma foto'), sem_novas)
      falando = false
      allow(ponte.instance_variable_get(:@saida)).to receive(:tocando?) { falando }
      allow(ligacao).to receive(:ler) do
        falando = true
        chegada
      end

      voltas(3)
      expect(voz).not_to have_received(:orientar).with(described_class::VISTO)

      falando = false
      voltas(1)
      expect(voz).to have_received(:orientar).with(described_class::VISTO).once
    end

    it 'a leitura que volta vazia depois do "deixa eu ver": ela diz que não abriu, e a espera não fica presa', :aggregate_failures do
      allow(ligacao).to receive(:mensagens_novas).and_return(novas('uma foto'), sem_novas)
      allow(ligacao).to receive(:ler).and_return(nada)
      nao_abriu = contexto(Autonomia::Agents::Voz::DocumentoNaLigacao::REGRAS[:sem_leitura])

      voltas(3)

      expect(voz).to have_received(:chegou).with([nao_abriu])
      expect(voz).to have_received(:orientar).with(described_class::VISTO).once
      expect(esperas).to be_empty
    end
  end
end
