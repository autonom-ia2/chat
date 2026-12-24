require 'rails_helper'
require 'async'

# #3642 A1 — a agente esperando uma ferramenta na ligação: não fica muda, avisa na janela, segue livre no teto, e o
# resultado que chega tarde nunca se perde. A ferramenta que escreve nunca roda duas vezes.
describe Waha::Ligacoes::Ia::EsperaDaFerramenta do
  let(:ligacao) { instance_double(Waha::Ligacoes::Ia::Ligacao, guardar_tardios: nil, esperar_tardios: nil, depois: nil) }
  let(:voz) { instance_double(Waha::Ligacoes::Ia::MotorDeVoz::Live, orientar: nil, chegou: nil) }
  let(:fila) { Queue.new }
  let(:chamada) { { nome: 'consultar_pedido', argumentos: '{"numero":42}', id: 'c1' } }
  let(:host) do
    Class.new do
      include Waha::Ligacoes::Ia::EsperaDaFerramenta

      attr_accessor :agora

      def initialize(ligacao, voz)
        @ligacao = ligacao
        @voz = voz
        @saida = Waha::Ligacoes::Ia::Saida.new
        @ultima_atividade = 0
        @agora = 0
        @call_id = 1
      end

      private

      def relogio = @agora

      def fora_do_laco = yield

      def para_a_voz = yield(@voz)
    end.new(ligacao, voz)
  end

  def espera(janela: 8, prazo: 1, escreve: false)
    allow(ligacao).to receive(:espera_da_ferramenta).and_return(janela: janela, prazo: prazo, escreve: escreve)
  end

  def executar(com = chamada) = Sync { host.send(:executar, com) }
  def pendentes = host.send(:pendentes)
  def rodando? = host.send(:ferramenta_rodando?)

  after { 5.times { fila << ['{}', nil] } }

  it 'o resultado dentro do teto volta à agente na hora' do
    espera
    allow(ligacao).to receive(:executar).and_return(['{"status":"enviado"}', nil])

    expect(executar).to eq(['{"status":"enviado"}', nil])
    expect(pendentes).to be_empty
    expect(rodando?).to be(false)
  end

  it 'a ferramenta que falha: a agente pergunta se o cliente quer alguém da equipe, sem chamar por conta própria' do
    espera
    allow(ligacao).to receive(:executar).and_raise(RuntimeError, 'o sistema caiu')

    expect(executar).to eq([described_class::FALHOU, nil])
    expect(pendentes).to be_empty
  end

  it 'a que escreve e falha no meio: pode ter feito o pedido, não roda de novo e vai como incerta' do
    espera(escreve: true)
    allow(ligacao).to receive(:executar).and_raise(RuntimeError, 'caiu no meio')

    expect(executar).to eq([described_class::FALHOU_ESCREVE, nil])
    expect(executar(chamada.merge(id: 'c2'))).to eq([described_class::NAO_REPETE, nil])
    expect(ligacao).to have_received(:executar).once

    host.send(:depois_das_ferramentas) { ligacao.depois }

    expect(ligacao).to have_received(:guardar_tardios).with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'incerta' }])
  end

  it 'duas respostas pedem a mesma ferramenta enquanto a primeira ainda lê como esperar: só uma roda' do
    allow(ligacao).to receive(:espera_da_ferramenta) do
      sleep 0.01
      { janela: 8, prazo: 1, escreve: false }
    end
    allow(ligacao).to receive(:executar).and_return(['{"status":"enviado"}', nil])

    Sync do |tarefa|
      primeira = tarefa.async { host.send(:executar, chamada) }

      expect(host.send(:executar, chamada.merge(argumentos: '{"numero":7}', id: 'c2'))).to eq([described_class::NAO_REPETE, nil])
      expect(primeira.wait).to eq(['{"status":"enviado"}', nil])
    end
    expect(ligacao).to have_received(:executar).once
  end

  describe 'passou do teto' do
    before do
      espera(prazo: 0.05)
      allow(ligacao).to receive(:executar) { fila.pop }
    end

    it 'a agente recebe DEMOROU e a conversa segue livre; o resultado que chega depois é contado na ligação, uma vez' do
      expect(executar).to eq([described_class::DEMOROU, nil])
      expect(rodando?).to be(false)

      fila << ['{"preco":"R$ 89"}', nil]
      pendentes.each_value { |pendente| pendente.thread.join(2) }
      host.send(:contar_as_tardias)
      host.send(:contar_as_tardias)

      expect(voz).to have_received(:chegou).once do |itens|
        expect(itens.sole.dig(:content, 0, :text)).to include('consultar_pedido', JSON.generate('{"preco":"R$ 89"}'))
      end
      expect(voz).to have_received(:orientar).with(described_class::FALE_O_TARDIO).once

      host.agora = described_class::OUVIDO + 1
      host.send(:contar_as_tardias)
      expect(pendentes).to be_empty
    end

    it 'contado pouco antes do fim pode não ter sido ouvido: vai também por escrito; o contado há mais tempo, não' do
      executar
      fila << ['{"preco":"R$ 89"}', nil]
      pendentes.each_value { |pendente| pendente.thread.join(2) }
      host.send(:contar_as_tardias)
      stub_const("#{described_class}::ESPERA_NO_FIM", 0.05)

      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(ligacao).to have_received(:guardar_tardios)
        .with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"preco":"R$ 89"}' }])
    end

    it 'com a despedida a caminho, o resultado tardio fica para o turno de depois' do
      executar
      host.instance_variable_set(:@despedir, true)
      fila << ['{"preco":"R$ 89"}', nil]
      pendentes.each_value { |pendente| pendente.thread.join(2) }

      host.send(:contar_as_tardias)

      expect(voz).not_to have_received(:chegou)
      expect(pendentes.size).to eq(1)
    end

    it 'o cliente mudou o pedido: a consulta velha fica superada e o resultado dela não é contado' do
      executar
      allow(ligacao).to receive(:executar).and_return(['{"preco":"R$ 120"}', nil])

      expect(executar(chamada.merge(argumentos: '{"numero":43}', id: 'c2'))).to eq(['{"preco":"R$ 120"}', nil])

      fila << ['{"preco":"R$ 89"}', nil]
      pendentes.each_value { |pendente| pendente.thread.join(2) }
      host.send(:contar_as_tardias)

      expect(voz).not_to have_received(:chegou)
      expect(pendentes).to be_empty
    end
  end

  describe 'a ferramenta que escreve (a emissão)' do
    before do
      espera(prazo: 0.05, escreve: true)
      allow(ligacao).to receive(:executar) { fila.pop }
    end

    it 'no teto, a agente diz que aguarda a confirmação; pedida de novo, não roda outra vez' do
      expect(executar).to eq([described_class::DEMOROU_ESCREVE, nil])
      expect(executar(chamada.merge(argumentos: '{"numero":99}', id: 'c2'))).to eq([described_class::NAO_REPETE, nil])
      expect(ligacao).to have_received(:executar).once
    end

    it 'falhou depois do teto: não conta "não deu", continua sem repetir e vai como incerta para a equipe conferir' do
      executar
      fila << :levanta
      pendentes.each_value do |pendente|
        pendente.thread = Thread.new do
          Thread.current.report_on_exception = false
          raise 'caiu depois do teto'
        end
        sleep 0.01 while pendente.thread.alive?
      end

      host.send(:contar_as_tardias)

      expect(voz).not_to have_received(:chegou)
      expect(executar(chamada.merge(id: 'c2'))).to eq([described_class::NAO_REPETE, nil])
      host.send(:depois_das_ferramentas) { ligacao.depois }
      expect(ligacao).to have_received(:guardar_tardios).with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'incerta' }])
    end
  end

  it 'a mesma consulta pedida de novo enquanto roda não roda duas vezes' do
    espera
    allow(ligacao).to receive(:executar) { fila.pop }

    Sync do |tarefa|
      primeira = tarefa.async { host.send(:executar, chamada) }

      expect(host.send(:executar, chamada.merge(id: 'c2'))).to eq([described_class::AINDA_RODANDO, nil])

      fila << ['{"status":"enviado"}', nil]
      expect(primeira.wait).to eq(['{"status":"enviado"}', nil])
    end
    expect(ligacao).to have_received(:executar).once
  end

  describe 'a fala enquanto a ferramenta roda' do
    let(:pendente) do
      described_class::Pendente.new(chamada: chamada, thread: Thread.new { fila.pop }, desde: 0, janela: 8, prazo: 50,
                                    escreve: false, lembretes: 0)
    end

    before { pendentes['c1'] = pendente }

    def no_segundo(segundos)
      host.agora = segundos
      host.send(:lembrar_a_espera)
    end

    def orientacoes
      textos = []
      allow(voz).to receive(:orientar) { |texto| textos << texto }
      yield
      textos
    end

    it 'com a linha calada, lembra que segue vendo; na janela avisa uma vez que demora; depois varia o tipo de fala' do
      falas = orientacoes do
        [3, 4.5, 6, 8.6, 12, 13.2, 17.8, 22.4, 27, 31.6].each { |segundo| no_segundo(segundo) }
      end

      expect(falas).to eq([described_class::ESPERA[0], described_class::JANELA_PASSOU, *described_class::DEPOIS_DA_JANELA,
                           described_class::DEPOIS_DA_JANELA[0]])
    end

    # Decisão do Rodrigo (11/12): nunca mais de ~6 s calada, antes e depois da janela, contados do fim da última fala.
    it 'a agente nunca fica mais de ~6 s calada: o lembrete sai a tempo de a fala (1,0 a 1,8 s depois) começar antes' do
      expect(described_class::FALA_DEPOIS + described_class::VOLTA + 1.8).to be <= described_class::SILENCIO_MAX

      momentos = []
      allow(voz).to receive(:orientar) { momentos << host.agora }
      (1..80).each { |meio| no_segundo(meio * 0.5) }

      intervalos = [momentos.first, *momentos.each_cons(2).map { |antes, depois| depois - antes }]
      expect(intervalos.max).to be <= described_class::FALA_DEPOIS + described_class::VOLTA
    end

    it 'a fala da agente zera a contagem: o lembrete conta do fim da última fala, não do lembrete anterior' do
      no_segundo(4.5)
      no_segundo(8)
      host.instance_variable_set(:@ultima_atividade, 11)

      falas = orientacoes do
        no_segundo(12.5)
        no_segundo(15.5)
      end

      expect(falas).to eq([described_class::DEPOIS_DA_JANELA[0]])
    end

    it 'o lembrete vai marcado como lembrete (a Realtime o descarta quando a ferramenta volta)' do
      no_segundo(4.5)

      expect(voz).to have_received(:orientar).with(described_class::ESPERA[0], lembrete: true)
    end

    it 'o lembrete que cairia em cima do aviso da janela vira o aviso, adiantado' do
      falas = orientacoes do
        no_segundo(5.6)
        no_segundo(8)
      end

      expect(falas).to eq([described_class::JANELA_PASSOU])
    end

    it 'com a agente falando ou o cliente falando, não interrompe' do
      host.instance_variable_set(:@cliente_falando, true)

      no_segundo(9)

      expect(voz).not_to have_received(:orientar)
    end

    it 'a ferramenta que passou do teto não segura a conversa nem pede fala' do
      pendente.tardia = true

      no_segundo(30)

      expect(voz).not_to have_received(:orientar)
      expect(rodando?).to be(false)
    end
  end

  describe 'no fim da ligação' do
    before { stub_const("#{described_class}::ESPERA_NO_FIM", 0.05) }

    def pendente(id, nome, thread, **resto)
      pendentes[id] = described_class::Pendente.new(chamada: { nome: nome, argumentos: '{}', id: id }, thread: thread, desde: 0,
                                                    janela: 8, prazo: 50, escreve: false, lembretes: 0, **resto)
    end

    def pronta(saida) = Thread.new { [saida, nil] }.tap(&:join)

    it 'o que não chegou à agente fica no registro antes do turno de depois; o superado, não' do
      pendente('c1', 'emitir_apolice', Thread.new { fila.pop }, escreve: true)
      pendente('c2', 'consultar_pedido', pronta('{"status":"enviado"}'), tardia: true)
      pendente('c3', 'consultar_status', Thread.new { fila.pop })
      pendente('c4', 'consultar_pedido', pronta('{"velho":true}'), tardia: true, superada: true)
      allow(ligacao).to receive(:guardar_tardios)

      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(ligacao).to have_received(:esperar_tardios).with(0.05).ordered
      expect(ligacao).to have_received(:guardar_tardios).with(
        [{ 'ferramenta' => 'emitir_apolice', 'estado' => 'incerta' },
         { 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' },
         { 'ferramenta' => 'consultar_status', 'estado' => 'sem_resposta' }]
      ).ordered
      expect(ligacao).to have_received(:depois).ordered
      expect(pendentes).to be_empty
    end

    it 'a ferramenta que levantou não derruba a gravação das outras' do
      falhou = Thread.new do
        Thread.current.report_on_exception = false
        raise 'o sistema caiu'
      end
      sleep 0.01 while falhou.alive?
      pendente('c1', 'consultar_status', falhou)
      pendente('c2', 'consultar_pedido', pronta('{"status":"enviado"}'), tardia: true)

      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(ligacao).to have_received(:guardar_tardios).with(
        [{ 'ferramenta' => 'consultar_status', 'estado' => 'falhou' },
         { 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' }]
      )
    end

    it 'sem ferramenta pendente, segue direto para o turno de depois' do
      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(ligacao).not_to have_received(:guardar_tardios)
      expect(ligacao).to have_received(:depois)
    end

    it 'a ferramenta que termina dentro da espera do fim vai como resultado' do
      espera_curta = Thread.new do
        sleep 0.01
        ['{"status":"enviado"}', nil]
      end
      pendente('c1', 'consultar_pedido', espera_curta)
      stub_const("#{described_class}::ESPERA_NO_FIM", 2)

      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(ligacao).to have_received(:guardar_tardios)
        .with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' }])
    end

    # #4147: a cobertura do seguro volta sozinha (CoberturaLidaJob); como resultado tardio, a pessoa a receberia duas vezes.
    it 'a resposta que já ficou agendada por escrito não vai também como resultado tardio' do
      stub_const("#{described_class}::ESPERA_NO_FIM", 0.05)
      rodando = Thread.new { sleep }
      rodando.thread_variable_set(Autonomia::Agents::Voz::SeguroNaLigacao::VAI_POR_ESCRITO, true)
      pendente('c1', 'seguros_do_cliente', rodando)
      pendente('c2', 'consultar_pedido', pronta('{"status":"enviado"}'))

      host.send(:depois_das_ferramentas) { ligacao.depois }
      rodando.kill

      expect(ligacao).to have_received(:guardar_tardios)
        .with([{ 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' }])
    end

    it 'a leitura do edital, que pode trazer CPF, fica cifrada no registro, e o turno de depois a abre', :aggregate_failures do
      guardado = nil
      allow(ligacao).to receive(:guardar_tardios) { |tardios| guardado = tardios.sole }
      pendente('c1', 'ler_edital_garantia', Thread.new { ['{"documento_de_quem_pede":"52998224725"}', nil] })

      host.send(:depois_das_ferramentas) { ligacao.depois }

      expect(guardado.to_json).not_to include('52998224725')
      expect(Autonomia::Agents::Voz::TardioDaLigacao.aberto(guardado)).to include('estado' => 'saiu', 'saida' => include('52998224725'))
      expect(Autonomia::Agents::Voz::TardioDaLigacao.aberto(guardado.merge('saida' => 'x'))).to include('estado' => 'falhou')
    end
  end
end
