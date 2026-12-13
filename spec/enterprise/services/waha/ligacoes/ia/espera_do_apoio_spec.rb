require 'rails_helper'
require 'async'

# #3759 (a ligação 6 pela porta oficial) — no GPT-Live, a agente delega ao backend das ferramentas e espera. A Ponte passa
# a saber dessa espera: a linha não fica calada nem vira "você ainda está aí?", e o backend que falha ou não responde vira
# uma frase verdadeira e o pedido feito por escrito depois da ligação, nunca andamento inventado.
describe Waha::Ligacoes::Ia::EsperaDoApoio do
  let(:conexao) do
    Class.new do
      attr_reader :enviadas, :a_ler

      def initialize
        @enviadas = []
        @a_ler = []
      end

      def enviar_json(mensagem)
        @enviadas << mensagem
      end

      def ler = @a_ler.shift

      def fechar; end
    end.new
  end
  let(:ligacao) do
    instance_double(Waha::Ligacoes::Ia::Ligacao, guardar_tardios: nil, esperar_tardios: nil, live?: true, 'pedidos_na_fila=': nil,
                                                 soltar_comparativo: nil, devido_do_apoio!: nil)
  end
  let(:voz) { Waha::Ligacoes::Ia::MotorDeVoz::Live.new(conexao) }
  let(:ponte) do
    Class.new do
      include Waha::Ligacoes::Ia::EventosDaVoz

      attr_accessor :agora

      def initialize(voz, ligacao)
        @voz = voz
        @ligacao = ligacao
        @saida = Waha::Ligacoes::Ia::Saida.new
        @ultima_atividade = 0
        @agora = 0
        @call_id = 6
      end

      private

      def relogio = @agora

      def segundos_de_ligacao = 0

      def fora_do_laco = yield

      def terminar(motivo)
        @fim = motivo if @fim.nil?
      end
    end.new(voz, ligacao)
  end

  # Um evento do Live chega: o motor traduz e a ponte trata (a fala escrita e o custo vão para a Ligacao, fora daqui).
  def do_live(tipo, dados = {})
    conexao.a_ler << { 'type' => tipo }.merge(dados)
    voz.ler.each { |evento| ponte.send(:tratar, *evento) unless %i[fala custo].include?(evento.first) }
  end

  def do_backend(tipo, dados = {})
    do_live('response.event', 'event' => { 'type' => tipo }.merge(dados))
  end

  def orientacoes
    conexao.enviadas.select { |mensagem| mensagem[:type] == 'session.instructions.append' }.pluck(:content)
  end

  def esperando? = ponte.send(:esperando_o_sistema?)

  def uma_volta_do_vigia_da_espera = ponte.send(:lembrar_a_espera)

  def fim_da_ligacao = ponte.send(:depois_das_ferramentas) { nil }

  # #3848: o cliente corrigiu um dado com a cotação rodando, e a agente delegou de novo.
  describe 'duas delegações na fila do backend' do
    def delegou(id) = do_live('session.delegation.created', 'delegation' => { 'id' => id })

    def respondeu(id)
      do_live('response.event', 'delegation_id' => id, 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } })
    end

    it 'a resposta da primeira não fecha a espera: a agente segue esperando a da correção' do
      delegou('d1')
      delegou('d2')

      respondeu('d1')
      expect(esperando?).to be(true)

      respondeu('d2')
      expect(esperando?).to be(false)
    end

    it 'a Ligacao sabe quantos pedidos estão na fila, e o comparativo segurado sai quando ela esvazia' do
      delegou('d1')
      delegou('d2')
      respondeu('d1')
      expect(ligacao).not_to have_received(:soltar_comparativo)

      respondeu('d2')

      expect(ligacao).to have_received(:pedidos_na_fila=).with(1).twice
      expect(ligacao).to have_received(:pedidos_na_fila=).with(2).once
      expect(ligacao).to have_received(:pedidos_na_fila=).with(0).once
      expect(ligacao).to have_received(:soltar_comparativo).once
    end

    # #3759, deploy sem perda: o registro sabe o que a agente deve ao cliente, gravado só quando muda.
    it 'grava no registro o pedido aberto, e o apaga quando o backend responde o último' do
      gravados = []
      allow(ligacao).to receive(:devido_do_apoio!) { |devido| gravados << devido }
      delegou('d1')
      delegou('d2')
      respondeu('d1')
      respondeu('d2')

      expect(gravados).to eq([[described_class::NAO_FEITA], []])
    end

    it 'a delegação sem id também sai da fila quando o backend responde: a próxima não conta como correção' do
      2.times do
        do_live('session.delegation.created')
        do_live('response.event', 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } })
      end

      expect(ligacao).not_to have_received(:pedidos_na_fila=).with(2)
      expect(ligacao).to have_received(:pedidos_na_fila=).with(0).twice
    end

    it 'com uma delegação de cada vez, nada fica segurado e nada precisa sair depois' do
      delegou('d1')
      respondeu('d1')
      delegou('d2')
      respondeu('d2')

      expect(ligacao).not_to have_received(:soltar_comparativo)
    end

    it 'a espera da segunda não herda a escrita da primeira: se ela passa do prazo, fica "não feita", não "incerta"' do
      delegou('d1')
      delegou('d2')
      ponte.instance_variable_get(:@espera_do_apoio).escritas << 'cotar_seguro_viagem'
      ponte.agora = 5
      respondeu('d1')
      ponte.instance_variable_set(:@ultima_atividade, 5 + described_class::PRAZO)
      ponte.agora = 5 + described_class::PRAZO + 1

      uma_volta_do_vigia_da_espera
      fim_da_ligacao

      expect(ligacao).to have_received(:guardar_tardios).with([described_class::NAO_FEITA])
    end

    it 'a agente desiste do backend com dois pedidos na fila: a fila esvazia e o segurado sai' do
      delegou('d1')
      delegou('d2')
      ponte.instance_variable_set(:@ultima_atividade, described_class::PRAZO)
      ponte.agora = described_class::PRAZO + 1

      uma_volta_do_vigia_da_espera

      expect(orientacoes).to eq([described_class::NAO_RESPONDEU])
      expect(ligacao).to have_received(:soltar_comparativo).once
    end
  end

  it 'da delegação até o backend responder, a agente está esperando: não é silêncio do cliente' do
    do_live('session.delegation.created')

    expect(esperando?).to be(true)

    do_backend('response.completed', 'response' => { 'usage' => { 'input_tokens' => 10 } })

    expect(esperando?).to be(false)
  end

  it 'a espera do backend não deixa a linha calada: o vigia lembra a agente de dizer que segue vendo' do
    do_live('session.delegation.created')
    ponte.agora = Waha::Ligacoes::Ia::EsperaDaFerramenta::FALA_DEPOIS + 0.5

    uma_volta_do_vigia_da_espera

    expect(orientacoes).to eq([Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas::ESPERA.first])
  end

  it 'o backend que falha: a agente diz a verdade, e o pedido vai por escrito depois da ligação' do
    do_live('session.delegation.created')
    do_backend('response.failed', 'response' => { 'error' => { 'code' => 'server_error', 'message' => 'boom' } })

    expect(esperando?).to be(false)
    expect(orientacoes).to eq([described_class::NAO_RESPONDEU])

    fim_da_ligacao

    expect(ligacao).to have_received(:guardar_tardios).with([described_class::NAO_FEITA])
  end

  it 'a delegação recusada pelo Live (o backend nunca responde): a agente não fica esperando à toa' do
    do_live('session.delegation.created')
    do_live('error', 'error' => { 'code' => 'responses_validation_failed', 'message' => 'Invalid schema' })

    expect(orientacoes).to eq([described_class::NAO_RESPONDEU])
    expect(esperando?).to be(false)
  end

  it 'o backend que não responde até o prazo: a agente para de esperar e promete por escrito' do
    do_live('session.delegation.created')
    ponte.instance_variable_set(:@ultima_atividade, described_class::PRAZO)
    ponte.agora = described_class::PRAZO + 1

    uma_volta_do_vigia_da_espera

    expect(orientacoes).to eq([described_class::NAO_RESPONDEU])
    expect(esperando?).to be(false)
  end

  # #3759, deploy sem perda: o pedido abandonado continua devido, até a resposta atrasada chegar.
  it 'o pedido abandonado no prazo segue gravado como devido; a resposta atrasada o tira' do
    gravados = []
    allow(ligacao).to receive(:devido_do_apoio!) { |devido| gravados << devido }
    do_live('session.delegation.created')
    ponte.instance_variable_set(:@ultima_atividade, described_class::PRAZO)
    ponte.agora = described_class::PRAZO + 1
    uma_volta_do_vigia_da_espera
    expect(gravados).to eq([[described_class::NAO_FEITA]])

    do_live('response.event', 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } })

    expect(gravados).to eq([[described_class::NAO_FEITA], []])
  end

  it 'a ligação que acaba com a espera já na fala da janela ("chega por escrito") deixa o pedido para o turno de depois' do
    do_live('session.delegation.created')
    ponte.agora = Waha::Ligacoes::Ia::EsperaDaFerramenta::JANELA + 1
    uma_volta_do_vigia_da_espera

    fim_da_ligacao

    expect(orientacoes).to eq([Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas::JANELA_PASSOU])
    expect(ligacao).to have_received(:guardar_tardios).with([described_class::NAO_FEITA])
  end

  # A despedida também é delegada (o backend chama encerrar_ligacao): o cliente que desliga logo não deixa pedido.
  it 'a ligação que acaba logo depois da delegação, sem promessa nenhuma, não deixa pedido para depois' do
    do_live('session.delegation.created')
    ponte.agora = 2

    fim_da_ligacao

    expect(ligacao).not_to have_received(:guardar_tardios)
  end

  it 'o backend que falha depois do prazo não repete a fala' do
    do_live('session.delegation.created')
    ponte.agora = described_class::PRAZO + 1
    uma_volta_do_vigia_da_espera
    do_backend('response.failed', 'response' => { 'error' => { 'code' => 'server_error' } })

    expect(orientacoes).to eq([described_class::NAO_RESPONDEU])
  end

  it 'o backend lento que responde depois de a agente desistir: o pedido foi atendido, nada fica para depois' do
    do_live('session.delegation.created')
    ponte.agora = described_class::PRAZO + 1
    uma_volta_do_vigia_da_espera
    do_backend('response.completed', 'response' => { 'usage' => {} })

    fim_da_ligacao

    expect(ligacao).not_to have_received(:guardar_tardios)
  end

  it 'o pedido abandonado continua para depois quando outra pergunta do cliente é respondida em seguida' do
    do_live('session.delegation.created')
    do_backend('response.failed', 'response' => { 'error' => { 'code' => 'server_error' } })
    do_live('session.delegation.created')
    do_backend('response.completed', 'response' => { 'usage' => {} })

    fim_da_ligacao

    expect(ligacao).to have_received(:guardar_tardios).with([described_class::NAO_FEITA])
  end

  # DA, 12/12: o backend que falha depois de uma ferramenta que escreve (a emissão) pode ter deixado o pedido entrar. O
  # turno de depois não refaz: a equipe confere.
  it 'o backend que falha depois de rodar uma ferramenta que escreve deixa o pedido como incerto, não para refazer' do
    allow(ligacao).to receive_messages(espera_da_ferramenta: { janela: 8, prazo: 40, escreve: true },
                                       executar: ['{"ok":true}', nil])
    do_live('session.delegation.created')
    do_backend('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'emitir_apolice',
                                                        'arguments' => '{}', 'call_id' => 'c1' })
    Sync { do_backend('response.completed', 'response' => { 'usage' => {} }) }
    do_backend('response.failed', 'response' => { 'error' => { 'code' => 'server_error' } })

    fim_da_ligacao

    expect(ligacao).to have_received(:guardar_tardios).with([{ 'ferramenta' => 'emitir_apolice', 'estado' => 'incerta' }])
  end

  it 'a resposta atrasada de outro pedido abandonado não tira o que falhou antes' do
    do_live('session.delegation.created')
    do_backend('response.failed', 'response' => { 'error' => { 'code' => 'server_error' } })
    ponte.agora = 30
    do_live('session.delegation.created')
    ponte.agora = 30 + described_class::PRAZO + 1
    uma_volta_do_vigia_da_espera
    do_backend('response.completed', 'response' => { 'usage' => {} })

    fim_da_ligacao

    expect(orientacoes).to eq([described_class::NAO_RESPONDEU] * 2)
    expect(ligacao).to have_received(:guardar_tardios).with([described_class::NAO_FEITA])
  end

  it 'a configuração recusada antes de qualquer delegação: nada é dito fora de hora, e a primeira delegação não espera' do
    do_live('error', 'error' => { 'code' => 'responses_validation_failed', 'message' => 'Invalid schema' })

    expect(orientacoes).to be_empty

    do_live('session.delegation.created')

    expect(orientacoes).to eq([described_class::NAO_RESPONDEU])
    expect(esperando?).to be(false)
  end

  it 'a resposta final do backend que chega antes de a Ponte terminar de devolver as saídas não reabre a espera' do
    do_live('session.delegation.created')
    do_backend('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'cotar_seguro_viagem',
                                                        'arguments' => '{}', 'call_id' => 'c1' })
    allow(ponte).to receive(:executar) do
      # O Live recebe a saída, segue e responde antes de a tarefa das ferramentas terminar.
      do_backend('response.completed', 'response' => { 'usage' => {} })
      ['{"ok":true}', nil]
    end

    Sync { do_backend('response.completed', 'response' => { 'usage' => {} }) }

    expect(esperando?).to be(false)
    fim_da_ligacao
    expect(ligacao).not_to have_received(:guardar_tardios)
  end

  it 'o backend que respondeu não deixa nada para depois' do
    do_live('session.delegation.created')
    do_backend('response.completed', 'response' => { 'usage' => {} })

    fim_da_ligacao

    expect(ligacao).not_to have_received(:guardar_tardios)
  end

  it 'com as ferramentas pedidas, a espera passa a ser delas; devolvidas as saídas, volta a ser do backend' do
    do_live('session.delegation.created')
    do_backend('response.output_item.done', 'item' => { 'type' => 'function_call', 'name' => 'cotar_seguro_viagem',
                                                        'arguments' => '{}', 'call_id' => 'c1' })
    allow(ponte).to receive(:executar) do
      expect(ponte.send(:esperas)).to be_empty
      ['{"ok":true}', nil]
    end

    Sync { do_backend('response.completed', 'response' => { 'usage' => {} }) }

    expect(ponte).to have_received(:executar)
    expect(esperando?).to be(true)
  end

  it 'no motor que chama a ferramenta direto (Realtime), nada espera backend nenhum' do
    realtime = Waha::Ligacoes::Ia::MotorDeVoz::Realtime.new(conexao)
    ponte.instance_variable_set(:@voz, realtime)
    allow(ponte).to receive(:executar).and_return(['{"ok":true}', nil])

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: [{ nome: 'consultar_base', argumentos: '{}', id: 'c1' }] }) }

    expect(esperando?).to be(false)
    fim_da_ligacao
    expect(ligacao).not_to have_received(:guardar_tardios)
  end

  # #3759, a ligação 9: o "pode sim" caiu no meio da fala, a agente terminou com "vou cotar, fica comigo" sem delegar e,
  # com o "tá bom" do cliente, ficou calada.
  describe 'a vez é da agente' do
    def cliente_terminou(momento)
      ponte.agora = momento
      ponte.send(:tratar, :comecou_a_falar, Waha::Ligacoes::Ia::EventosDaVoz::SEM_CORTAR)
      ponte.send(:tratar, :parou_de_falar)
    end

    # A fala da agente tocou inteira: a Saida esvazia.
    def agente_falou(momento)
      ponte.agora = momento
      ponte.send(:tratar, :falou, "\x01\x02".b, 'live-1')
      ponte.instance_variable_get(:@saida).interromper
    end

    it 'o cliente terminou de falar e a agente não falou nem delegou: ela é avisada, uma vez só' do
      cliente_terminou(10)
      ponte.agora = 10 + described_class::VEZ_DA_AGENTE - 0.5
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to be_empty

      ponte.agora = 10 + described_class::VEZ_DA_AGENTE
      uma_volta_do_vigia_da_espera
      ponte.agora += 1
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to eq([described_class::A_VEZ_E_SUA])
    end

    it 'a agente que respondeu ou delegou depois da fala do cliente não é avisada' do
      cliente_terminou(10)
      agente_falou(11)
      cliente_terminou(20)
      do_live('session.delegation.created')
      do_backend('response.completed', 'response' => { 'usage' => {} })
      ponte.agora = 30
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to be_empty
    end

    it 'o cliente que volta a falar depois do aviso conta de novo' do
      cliente_terminou(10)
      ponte.agora = 13
      uma_volta_do_vigia_da_espera
      cliente_terminou(20)
      ponte.agora = 23
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to eq([described_class::A_VEZ_E_SUA] * 2)
    end

    it 'com o cliente ainda falando, nada' do
      cliente_terminou(10)
      ponte.send(:tratar, :comecou_a_falar, Waha::Ligacoes::Ia::EventosDaVoz::SEM_CORTAR)
      ponte.agora = 20
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to be_empty
    end

    it 'no motor em que o modelo chama a ferramenta direto (Realtime), nada' do
      allow(ligacao).to receive(:live?).and_return(false)
      cliente_terminou(10)
      ponte.agora = 20
      uma_volta_do_vigia_da_espera

      expect(orientacoes).to be_empty
    end
  end
end
