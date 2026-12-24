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

      def segundos_de_ligacao = 0

      # A fala escrita vai para a Ligacao, fora daqui.
      def fora_do_laco; end

      def terminar(motivo)
        @fim = motivo if @fim.nil?
      end
    end.new(voz)
  end

  # Um evento da Realtime chega: o motor de voz traduz e a ponte trata.
  def chega(evento)
    voz.traduzir(evento).each { |traduzido| ponte.send(:tratar, *traduzido) }
  end

  # #4147: o áudio do motor também fecha quando o cliente desliga. Quem desliga depois de um tempo sem ouvir nada perdeu a fala.
  it 'diz à ligação se o áudio caiu ou se o cliente desligou' do
    ligacao = instance_spy(Waha::Ligacoes::Ia::Ligacao)
    ponte.instance_variable_set(:@ligacao, ligacao)
    allow(ponte).to receive(:fora_do_laco).and_yield

    expect(ponte.send(:sem_perguntas_ate_voltar) { true }).to be(true)
    allow(ponte).to receive(:relogio).and_return(0, 8)
    ponte.send(:sem_perguntas_ate_voltar) { :encerrada }
    expect(ligacao).to have_received(:audio_perdido_ate).with(Float, desligou: false).twice

    allow(ponte).to receive(:relogio).and_return(0, 1)
    expect(ponte.send(:sem_perguntas_ate_voltar) { :encerrada }).to eq(:encerrada)
    expect(ligacao).to have_received(:audio_perdido_ate).with(Float, desligou: true).once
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

  # #3659 — o corte é o padrão: na Realtime, o cliente que fala por cima esvazia a fila e o motor corta a resposta.
  it 'na Realtime o cliente que fala por cima continua cortando a fala da agente' do
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_1')

    chega({ 'type' => 'input_audio_buffer.speech_started' })

    expect(ponte.estado(:@saida)).not_to be_tocando
    expect(conexao.enviadas.pluck(:type)).to eq(%w[conversation.item.truncate])
  end

  # #3659 — no GPT-Live quem para de falar é o modelo: o motor de voz avisa que o cliente falou sem pedir o corte.
  it 'o cliente ouvido por um motor que não corta: a ponte sabe que ele falou, e a fila da agente não esvazia' do
    ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')

    ponte.send(:tratar, :comecou_a_falar, described_class::SEM_CORTAR)

    expect(ponte.estado(:@cliente_falou)).to be(true)
    expect(ponte.estado(:@saida)).to be_tocando
    expect(conexao.enviadas).to be_empty
  end

  # #3659 / #3642 — nos dois motores a agente segue falando e ouvindo enquanto a ferramenta roda: as ferramentas rodam ao
  # lado da leitura.
  it 'as ferramentas de uma resposta rodam ao lado, e as saídas voltam ao motor de voz' do
    allow(ponte).to receive(:executar).and_return(['{"ok":true}', nil])
    chamadas = [{ nome: 'consultar_base', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas }) }

    expect(conexao.enviadas.pluck(:type)).to eq(%w[conversation.item.create response.create])
  end

  # Como a conversa anda enquanto a ferramenta roda, o encerrar vale pelo que aconteceu até ela voltar.
  it 'o cliente que fala enquanto a ferramenta de encerrar roda desfaz o encerramento' do
    allow(ponte).to receive(:executar) do
      ponte.send(:tratar, :comecou_a_falar, described_class::SEM_CORTAR)
      ['{"ok":true}', :encerrar]
    end
    ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')
    chamadas = [{ nome: 'encerrar_ligacao', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas }) }

    expect(ponte.estado(:@encerrar)).to be_falsey
    expect(ponte.estado(:@despedir)).to be_falsey
  end

  it 'a despedida dita enquanto a ferramenta de encerrar roda conta: a ponte não pede outra' do
    allow(ponte).to receive(:executar) do
      ponte.send(:tratar, :falou, 'ab' * 960, 'live-1')
      ['{"ok":true}', :encerrar]
    end
    chamadas = [{ nome: 'encerrar_ligacao', argumentos: '{}', id: 'c1' }]

    Sync { ponte.send(:tratar, :respondeu, { despedida: false, chamadas: chamadas }) }

    expect(ponte.estado(:@encerrar)).to be(true)
    expect(conexao.enviadas.pluck(:type)).to eq(%w[conversation.item.create])
  end

  # #3659 — a despedida no GPT-Live. O que vale é "a agente falou desde a última fala do cliente": quem zera é a fala do
  # cliente, e não a delegação. As duas ordens dão no mesmo, sem segunda despedida.
  describe 'com o motor do GPT-Live, quando o cliente se despede' do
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
    let(:voz) { Waha::Ligacoes::Ia::MotorDeVoz::Live.new(conexao) }
    let(:encerrar) { { 'type' => 'function_call', 'name' => 'encerrar_ligacao', 'arguments' => '{}', 'call_id' => 'c1' } }

    before { allow(ponte).to receive(:executar).and_return(['{"ok":true}', :encerrar]) }

    # Um evento do Live chega: o motor monta e a ponte trata (a fala escrita e o custo vão para a Ligacao, fora daqui).
    def do_live(tipo, dados = {})
      conexao.a_ler << { 'type' => tipo }.merge(dados)
      voz.ler.each { |evento| ponte.send(:tratar, *evento) unless %i[fala custo].include?(evento.first) }
    end

    def cliente_se_despede
      do_live('session.input_transcript.delta', 'delta' => ' Obrigado, tchau')
    end

    def agente_fala
      do_live('session.output_audio.delta', 'delta' => Base64.strict_encode64(([2000] * 1600).pack('s<*')))
    end

    def agente_cala
      16.times { do_live('session.output_audio.delta', 'delta' => Base64.strict_encode64("\x00".b * 3200)) }
    end

    def backend_pede_para_encerrar
      do_live('response.event', 'event' => { 'type' => 'response.output_item.done', 'item' => encerrar })
      do_live('response.event', 'event' => { 'type' => 'response.completed', 'response' => { 'usage' => {} } })
    end

    def tipos
      conexao.enviadas.pluck(:type)
    end

    it 'a agente delega, se despede e o backend encerra (a ordem das provas): desliga sem pedir outra despedida' do
      Sync do
        ponte.send(:tratar, :falou, 'ab' * 960, 'live-0')
        cliente_se_despede
        do_live('session.delegation.created')
        agente_fala
        backend_pede_para_encerrar
      end

      expect(ponte.estado(:@encerrar)).to be(true)
      expect(tipos).to eq(%w[response.item.create response.create])
    end

    it 'a agente se despede e só depois delega: também desliga sem pedir outra despedida' do
      Sync do
        cliente_se_despede
        agente_fala
        agente_cala
        do_live('session.delegation.created')
        backend_pede_para_encerrar
      end

      expect(ponte.estado(:@encerrar)).to be(true)
      expect(tipos).to eq(%w[response.item.create response.create])
    end

    # #3673 — a única fala do cliente chega transcrita depois de a agente tomar a vez: não desfaz o encerrar, e a fala
    # dele diz que a voz chegou. Desliga como despedida. Com o backend trabalhando, ela sai na hora (#3988): pode ser o "sim"
    # que a ferramenta pedida vai ler.
    it 'liguei errado, pode encerrar: a transcrição atrasada não desfaz o encerrar e a ligação não termina como sem som' do
      eventos = []
      Sync do
        10.times { do_live('session.output_audio.delta', 'delta' => Base64.strict_encode64("\x00".b * 3200)) }
        do_live('session.delegation.created', 'offset_ms' => 900)
        agente_fala
        backend_pede_para_encerrar
        conexao.a_ler << { 'type' => 'session.input_transcript.delta', 'delta' => ' Liguei errado, pode encerrar', 'start_ms' => 200,
                           'end_ms' => 900 }
        eventos = voz.ler
        eventos.each { |evento| ponte.send(:tratar, *evento) }
      end

      expect(eventos.assoc(:fala)).to include('cliente', 'Liguei errado, pode encerrar')
      expect(ponte.estado(:@encerrar)).to be(true)
      expect(ponte.estado(:@cliente_falou)).to be(true)
    end

    it 'o backend encerra sem a agente ter falado desde a fala do cliente: a ponte pede a despedida e desliga no fim dela' do
      Sync do
        ponte.send(:tratar, :falou, 'ab' * 960, 'live-0')
        cliente_se_despede
        do_live('session.delegation.created')
        backend_pede_para_encerrar
      end

      expect(ponte.estado(:@encerrar)).to be_falsey
      expect(tipos).to eq(%w[response.item.create response.create session.instructions.append])

      agente_fala
      agente_cala

      expect(ponte.estado(:@encerrar)).to be(true)
    end
  end

  # #3606 V6 — "sem som" é a ligação em que a detecção de voz nunca ouviu o cliente. A transcrição não decide: ela pode
  # falhar ou atrasar numa ligação em que o cliente falou o tempo todo.
  it 'a fala transcrita do cliente também diz que ele falou; a da agente, não' do
    ponte.send(:tratar, :fala, 'agente', 'Olá!')
    expect(ponte.estado(:@cliente_falou)).to be_falsey

    ponte.send(:tratar, :fala, 'cliente', 'Oi')

    expect(ponte.estado(:@cliente_falou)).to be(true)
  end

  # #3988: a pergunta que a emissão pede é a fala que começou depois da recusa, fora da espera do sistema.
  it 'a fala transcrita da agente vai com a hora do primeiro pedaço dela e se ela esperava o sistema' do
    gravadas = []
    ligacao = Object.new
    ligacao.define_singleton_method(:fala) { |*dados| gravadas << dados }
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.define_singleton_method(:fora_do_laco) { |&bloco| bloco.call }

    travel_to(Time.zone.at(1_000)) { ponte.send(:tratar, :falou, 'ab' * 960, 'item_1') }
    ponte.send(:pendentes)['c1'] = Waha::Ligacoes::Ia::EsperaDaFerramenta::Pendente.new(tardia: false)
    travel_to(Time.zone.at(1_005)) do
      ponte.send(:tratar, :falou, 'ab' * 960, 'item_2')
      ponte.send(:tratar, :falou, 'ab' * 960, 'item_1')
    end
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_1', 'transcript' => 'Está certo?' })
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_2', 'transcript' => 'Só um instante' })
    ponte.send(:tratar, :fala, 'cliente', 'Está')

    expect(gravadas).to eq([['agente', 'Está certo?', 0, { fala: 'item_1', comecou: 1_000.0 }],
                            ['agente', 'Só um instante', 0, { fala: 'item_2', comecou: 1_005.0, espera: true }],
                            ['cliente', 'Está', 0, {}]])
  end

  # #3988: o "pode emitir" dito por cima da pergunta não responde a ela.
  it 'a fala cortada pelo cliente vai marcada: antes da transcrição, junto dela; depois, na fala já gravada' do
    gravadas = []
    ligacao = Object.new
    ligacao.define_singleton_method(:fala) { |*dados| gravadas << dados }
    ligacao.define_singleton_method(:fala_cortada) { |id| gravadas << [:cortada, id] }
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.define_singleton_method(:fora_do_laco) { |&bloco| bloco.call }
    allow(voz).to receive(:interrompeu)

    ponte.send(:tratar, :falou, 'ab' * 960, 'item_1')
    chega({ 'type' => 'input_audio_buffer.speech_started' })
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_1', 'transcript' => 'Está certo?' })
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_2')
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_2', 'transcript' => 'Usei o dia 20.' })
    chega({ 'type' => 'input_audio_buffer.speech_started' })

    expect(gravadas.first.last).to include(fala: 'item_1', cortada: true)
    expect(gravadas.second.last).not_to have_key(:cortada)
    expect(gravadas.last).to eq([:cortada, 'item_2'])

    # Duas falas na fila: a que tocava e a que vinha depois, já transcrita. O corte descarta as duas.
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_3')
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_4')
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_4', 'transcript' => 'Está certo?' })
    chega({ 'type' => 'input_audio_buffer.speech_started' })
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_3', 'transcript' => 'Usei o dia 20.' })
    expect(gravadas[-2]).to eq([:cortada, 'item_4'])
    expect(gravadas.last.last).to include(fala: 'item_3', cortada: true)

    # A que já tocou inteira, com a transcrição atrasada, não é cortada pelo "sim" do cliente.
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_5')
    ponte.estado(:@saida).quadro
    chega({ 'type' => 'input_audio_buffer.speech_started' })
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_5', 'transcript' => 'Está certo?' })
    expect(gravadas.last.last).not_to have_key(:cortada)
  end

  # #4147: a resposta que ele não ouviu vai por escrito.
  it 'quem desliga com a fala ainda na fila não a ouviu: ela vai marcada, transcrita antes ou só no fim' do
    gravadas = []
    ligacao = Object.new
    ligacao.define_singleton_method(:fala) { |*dados| gravadas << dados }
    ligacao.define_singleton_method(:fala_cortada) { |id| gravadas << [:cortada, id] }
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.define_singleton_method(:fora_do_laco) { |&bloco| bloco.call }

    ponte.send(:tratar, :falou, 'ab' * 960, 'item_1')
    ponte.send(:tratar, :falou, 'ab' * 960, 'item_2')
    chega({ 'type' => 'response.output_audio_transcript.done', 'item_id' => 'item_1', 'transcript' => 'Cobre, sim.' })
    ponte.send(:ultimos_eventos, [[:fala, 'agente', 'A franquia é', 'item_2']])

    expect(gravadas.second).to eq([:cortada, 'item_1'])
    expect(gravadas.last.last).to include(fala: 'item_2', cortada: true)
  end

  it 'o corte que o Live conta depois de gravada a fala vai para a fala gravada' do
    ligacao = instance_double(Waha::Ligacoes::Ia::Ligacao, fala_cortada: nil)
    ponte.instance_variable_set(:@ligacao, ligacao)
    ponte.define_singleton_method(:fora_do_laco) { |&bloco| bloco.call }

    ponte.send(:tratar, :cortou, 'live-3')

    expect(ligacao).to have_received(:fala_cortada).with('live-3')
  end

  it 'a detecção de voz ouviu o cliente: a ponte guarda que ele falou, mesmo sem transcrição' do
    expect(ponte.estado(:@cliente_falou)).to be_falsey

    chega({ 'type' => 'input_audio_buffer.speech_started' })

    expect(ponte.estado(:@cliente_falou)).to be(true)
  end
end
