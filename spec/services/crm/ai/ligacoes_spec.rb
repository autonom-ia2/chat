require 'rails_helper'

# #3637 (item 1): a IA do CRM e a da Automação leem a ligação do WhatsApp. Cada ligação encerrada entra como um item da
# conversa, na ordem do tempo, com o texto da memória dos agentes (Autonomia::Agents::LinhaDoTempo). Um exemplo por
# leitor prova que ele enxerga a ligação; a conversa sem ligação lê o mesmo de antes. A IA paga é simulada: aqui se prova
# o que vai para ela.
RSpec.describe Crm::Ai::Ligacoes do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }
  let(:pipeline) { create_crm_pipeline(account: account, user: admin).first }
  let(:inbox) { create_crm_inbox(account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create_crm_conversation(account: account, inbox: inbox, contact: contact) }
  let(:card) do
    account.crm_cards.create!(pipeline: pipeline, stage: pipeline.stages.first, title: 'Lead', contact: contact,
                              primary_conversation: conversation, currency: 'BRL', created_at: inicio - 1.hour)
  end
  let(:inicio) { 3.hours.ago.change(usec: 0) }
  let(:resumo) { { 'estado' => 'pronto', 'quis' => 'quer cotar seguro auto', 'combinado' => 'enviar proposta amanhã' } }
  let(:texto_da_ligacao) do
    'Ligação do cliente, atendida por Marina, da equipe (4 min). O cliente quis: "quer cotar seguro auto". ' \
      'Ficou combinado: "enviar proposta amanhã".'
  end

  let(:do_cliente_da_ligacao) { 'O cliente quis: "quer cotar seguro auto".' }
  # #3759: a linha da ligação nos dois formatos. Os leitores abaixo rodam com os dois, e o WAHA lê o mesmo de antes.
  let(:cartao) { false }

  def mensagem(tipo, texto, minuto, **attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: tipo, content: texto,
                     created_at: inicio + minuto.minutes, **attrs)
  end

  # A linha da ligação na conversa e a Call dela. Atendida: Marina, 4 min, com o resumo. Sem atender: perdida.
  # atendida: true (Marina, da equipe), :ia (só a agente de IA) ou false. cartao: a linha da API oficial (#3759), o cartão
  # `voice_call` que o Chatwoot grava como mensagem do cliente ("WhatsApp Call").
  def ligacao(minuto, atendida: true, direction: :incoming, meta: { 'resumo' => resumo }, **opcoes)
    com_cartao = opcoes.fetch(:cartao, cartao)
    linha = linha_da_ligacao(minuto, direction, com_cartao)
    quando = inicio + minuto.minutes
    meta = meta.merge('agente_ia' => 1) if atendida == :ia
    atributos = atributos_da_ligacao(atendida, quando, opcoes[:status])
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: contact,
                  provider: com_cartao ? :whatsapp : :waha, direction: direction,
                  message: linha, meta: meta, created_at: quando, updated_at: quando + 4.minutes, **atributos)
    linha
  end

  def linha_da_ligacao(minuto, direction, cartao)
    return mensagem(:activity, 'Ligação atendida por Marina', minuto) unless cartao

    mensagem(direction == :outgoing ? :outgoing : :incoming, 'WhatsApp Call', minuto, content_type: :voice_call)
  end

  def atributos_da_ligacao(atendida, quando, status)
    return { status: status || 'no_answer' } unless atendida

    { status: status || 'completed', started_at: quando, duration_seconds: 240, accepted_by_agent: (marina unless atendida == :ia) }
  end

  describe '.com_linhas e Leitura' do
    it 'soma só a linha da ligação encerrada; a que ainda toca e a outra atividade ficam de fora' do
      mensagem(:incoming, 'oi', 0)
      mensagem(:activity, 'Conversa atribuída a Marina', 1)
      encerrada = ligacao(2)
      ligacao(3, status: 'ringing')

      lidas = described_class.com_linhas(conversation.messages, account.id, conversation.id).reorder(:id).to_a

      expect(lidas.map(&:content)).to eq(['oi', 'Ligação atendida por Marina'])
      expect(described_class::Leitura.new(account.id).carregar(lidas).texto(encerrada)).to eq(texto_da_ligacao)
    end

    it 'o cartão da API oficial é a linha da ligação, nunca fala do cliente; o que ainda toca fica de fora (#3759)' do
      mensagem(:incoming, 'oi', 0)
      encerrada = ligacao(2, cartao: true)
      ligacao(3, status: 'ringing', cartao: true)

      lidas = described_class.com_linhas(conversation.messages, account.id, conversation.id).reorder(:id).to_a
      leitura = described_class::Leitura.new(account.id).carregar(lidas)

      expect(lidas).to eq([conversation.messages.find_by(content: 'oi'), encerrada])
      expect(described_class.linha?(encerrada)).to be(true)
      expect(leitura.texto(encerrada)).to eq(texto_da_ligacao)
      expect(described_class.com_linhas(conversation.messages, account.id, conversation.id, tipos: :incoming).reorder(:id).to_a)
        .to eq(lidas)
      expect(described_class.sem_cartoes(conversation.messages).pluck(:content)).to eq(['oi'])
    end

    it 'sem resumo leva as últimas falas; sem nada, a linha com quem atendeu e quanto durou (nunca vazio)' do
      falas = [{ 'lado' => 'cliente', 'texto' => 'pode mandar amanhã' }, { 'lado' => 'atendente', 'texto' => 'mando sim' }]
      com_falas = ligacao(0, meta: { 'falas' => falas })
      sem_nada = ligacao(10, meta: {})
      perdida = ligacao(20, atendida: false, meta: {})
      leitura = described_class::Leitura.new(account.id).carregar([com_falas, sem_nada, perdida])

      expect(leitura.texto(com_falas)).to end_with('Últimas falas: "Cliente: pode mandar amanhã / Atendente: mando sim"')
      expect(leitura.texto(sem_nada)).to eq('Ligação do cliente, atendida por Marina, da equipe (4 min).')
      expect(leitura.texto(perdida)).to eq('Ligação do cliente que ninguém atendeu.')
    end

    it 'lê as ligações de uma lista numa consulta, não uma por linha' do
      linhas = [ligacao(0), ligacao(10), ligacao(20)]
      leitura = described_class::Leitura.new(account.id)
      consultas = 0
      contar = ->(*, payload) { consultas += 1 if payload[:sql].include?('FROM "calls"') }

      ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') { leitura.carregar(linhas) && linhas.map { leitura.texto(it) } }

      expect(consultas).to eq(1)
    end

    it 'nova_depois?: a ligação do cliente que terminou depois é fato novo; a nossa que ele não atendeu, não' do
      ligacao(10, atendida: false, direction: :outgoing)
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio)).to be(false)

      ligacao(20)
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio + 22.minutes)).to be(true)
      Call.find_by(message_id: Message.maximum(:id)).update!(meta: { 'resumo' => resumo, 'ended_at' => (inicio + 21.minutes).to_i })
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio + 22.minutes)).to be(false)
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio + 30.minutes)).to be(false)
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio, inicio + 20.minutes)).to be(false)
      # O fim gravado tem precisão de segundo: o mesmo segundo conta como dentro.
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio + 21.minutes + 0.5.seconds)).to be(true)
      expect(described_class.nova_depois?(account.id, [conversation.id], inicio, inicio + 21.minutes)).to be(true)
    end
  end

  describe Crm::Ai::ContextBuilder do
    it 'a ligação entra como item "call", na ordem do tempo, e a conversa sem ligação lê o mesmo de antes' do
      mensagem(:incoming, 'oi', 0)
      mensagem(:activity, 'Conversa atribuída a Marina', 1)
      sem_ligacao = described_class.new(card: card).perform[:recent_messages]
      expect(sem_ligacao.map { it.slice(:role, :content) }).to eq([{ role: 'customer', content: 'oi' }])

      ligacao(5)
      mensagem(:outgoing, 'combinado!', 10, sender: admin)

      lidas = described_class.new(card: card).perform[:recent_messages]
      expect(lidas.map { it[:role] }).to eq(%w[customer call human_agent])
      expect(lidas.second[:content]).to eq(texto_da_ligacao)
    end

    it 'a ligação da API oficial entra como "call", não como o cliente dizendo "WhatsApp Call" (#3759)' do
      mensagem(:incoming, 'oi', 0)
      ligacao(5, cartao: true)

      lidas = described_class.new(card: card).perform[:recent_messages]

      expect(lidas.map { it.slice(:role, :content) }).to eq([{ role: 'customer', content: 'oi' }, { role: 'call', content: texto_da_ligacao }])
    end

    it 'só a ligação, sem nenhuma mensagem escrita, chega à IA de etapa, e o retorno pode citar o combinado' do
      ligacao(0)

      lidas = described_class.new(card: card, janela: :avaliacao).perform[:recent_messages]

      expect(lidas.map { it[:role] }).to eq(%w[call])
      expect(Crm::Ai::QuoteVerifier.new(quote: 'enviar proposta amanhã', messages: lidas)).to be_verified
    end

    it 'leva o id local da memória: a ligação pode provar fato' do
      linha = ligacao(0)

      contexto = described_class.new(card: card, memoria: true).perform

      expect(contexto[:recent_messages].sole[:ref]).to eq('m1')
      expect(contexto[:memoria_refs]).to eq('m1' => linha.id)
    end

    it 'com `ate`, só a ligação que já tinha terminado naquele instante' do
      ligacao(10)

      expect(described_class.new(card: card, ate: inicio + 12.minutes).mensagens).to be_empty
      expect(described_class.new(card: card, ate: inicio + 20.minutes).mensagens.map { it[:role] }).to eq(%w[call])
    end
  end

  # Cada leitor com a linha do WAHA (atividade) e com o cartão da API oficial (voice_call, mensagem do cliente).
  shared_examples 'os leitores da ligação' do
    describe Autonomia::Decisores::Estado do
      it 'as mensagens do cliente e as dos dois lados trazem a ligação, sem autor na frente' do
        mensagem(:incoming, 'oi', 0)
        ligacao(5)

        recebidas = described_class.new(conversation: conversation, leituras: %w[mensagens_recentes]).conversa[:messages]
        dos_dois = described_class.new(conversation: conversation, leituras: %w[mensagens_com_respostas]).conversa[:messages]

        expect(recebidas).to eq(['oi', texto_da_ligacao])
        expect(dos_dois).to eq(['Customer: oi', texto_da_ligacao])
      end

      it 'na IA de assunto (papeis), a ligação leva a hora e "Phone call", como as outras linhas levam quem falou' do
        ligacao(5)
        hora = (inicio + 5.minutes).in_time_zone(Crm::Ai::Config.resolved_timezone(account: account, contact: contact)).strftime('%H:%M')

        lidas = described_class.new(conversation: conversation, leituras: %w[mensagens_com_respostas], papeis: true).conversa[:messages]

        expect(lidas).to eq(["[#{hora}] Phone call: #{texto_da_ligacao}"])
      end
    end

    describe Crm::Ai::EvidenciaDaEtapa do
      it 'a ligação do cliente entre a decisão da IA e a da pessoa é fato novo, e o trecho da conversa a mostra' do
        ligacao(10)
        evidencia = described_class.new(stage: pipeline.stages.first)

        expect(evidencia.send(:mensagem_nova?, card, inicio, inicio + 1.hour)).to be(true)
        expect(evidencia.send(:mensagem_nova?, card, inicio + 30.minutes, inicio + 1.hour)).to be(false)
        expect(Crm::Ai::TrechoDaConversa.de(card, ate: inicio + 1.hour).map { it[:role] }).to eq(%w[call])
      end
    end

    describe Crm::Memoria::Origem do
      it 'a linha da ligação é `ligacao` e vale como prova; a outra atividade continua sistema' do
        linha = ligacao(0)
        aviso = mensagem(:activity, 'Conversa atribuída a Marina', 1)

        expect(described_class.classificar(linha)).to have_attributes(autor_tipo: 'ligacao', descartavel?: false)
        expect(described_class.classificar(aviso).autor_tipo).to eq('sistema')
        # A prova da memória é só o que veio do cliente: sem o cabeçalho de quem atendeu.
        expect(Crm::Memoria::Normal.texto_da_mensagem(linha)).to eq(do_cliente_da_ligacao)
      end

      it 'o "sim" repetido depois de uma ligação é resposta, não duplicata' do
        mensagem(:incoming, 'sim', 0)
        ligacao(1)
        repetido = mensagem(:incoming, 'sim', 1)

        expect(described_class.classificar(repetido).duplicata_de_message_id).to be_nil
      end
    end

    describe Crm::Ai::ConversationSummarizer do
      it 'a ligação nova vence o resumo guardado (entra na conta da mensagem mais recente)' do
        mensagem(:incoming, 'oi', 0)
        linha = ligacao(5)

        expect(described_class.new(card: card).send(:source_message_id)).to eq(linha.id)
      end

      it 'o resumo guardado antes de o resumo da ligação chegar fica velho' do
        linha = ligacao(5)
        resumidor = described_class.new(card: card)
        card.update!(metadata: { 'ai' => { 'summary' => 'antigo', 'summary_generated_at' => 1.minute.ago.iso8601,
                                           'summary_source_message_id' => linha.id } })
        expect(resumidor.send(:cache_fresh?)).to be(true)

        # O resumo da ligação chega por merge_meta! (Waha::Ligacoes::Resumo), que não toca o updated_at.
        Call.find_by(message_id: linha.id).merge_meta!('resumo' => resumo.merge('em' => Time.current.to_i))
        expect(resumidor.send(:cache_fresh?)).to be(false)
      end
    end

    describe Crm::Ai::PedidoAnterior do
      it 'as mensagens da vida do pedido anterior trazem a ligação' do
        mensagem(:incoming, 'oi', 0)
        linha = ligacao(5)
        allow(card).to receive(:closed_at).and_return(inicio + 1.hour)

        expect(described_class.mensagens(card, fora: []).map(&:id)).to include(linha.id)
      end

      it 'a ligação que ainda corria quando o pedido fechou fica de fora' do
        linha = ligacao(5)
        allow(card).to receive(:closed_at).and_return(inicio + 7.minutes)

        expect(described_class.mensagens(card, fora: []).map(&:id)).not_to include(linha.id)
      end
    end

    describe Crm::FollowUps::AutoFollowupPlanner do
      let(:planner) { described_class.new(pipeline: pipeline) }

      it 'a ligação atendida conta como troca dos dois lados' do
        mensagem(:incoming, 'oi', 0)
        mensagem(:outgoing, 'olá', 1, sender: admin)
        expect(planner.send(:sufficient_two_way_exchange?, conversation)).to be(false)

        ligacao(5)
        expect(planner.send(:sufficient_two_way_exchange?, conversation)).to be(true)
      end

      it 'sem texto do cliente, uma mensagem nossa e uma ligação atendida não são troca dos dois lados' do
        mensagem(:outgoing, 'olá', 0, sender: admin)
        ligacao(5)

        expect(planner.send(:sufficient_two_way_exchange?, conversation)).to be(false)
      end

      it 'a última foi a ligação: a do cliente sem ninguém atender é dele; a atendida é nossa' do
        mensagem(:outgoing, 'olá', 0, sender: admin)
        ligacao(5, atendida: false)
        expect(planner.send(:last_message_role, conversation)).to eq('customer')

        mensagem(:incoming, 'oi', 6)
        ligacao(10)
        expect(planner.send(:last_message_role, conversation)).to eq('agent')
      end
    end

    describe Crm::FollowUps::CadenceAnchor do
      it 'a ligação atendida move a âncora; a que ninguém atendeu, não' do
        mensagem(:incoming, 'oi', 0)
        ligacao(20, atendida: false)
        expect(described_class.new(conversation).at).to be_within(1.second).of(inicio)

        ligacao(30)
        expect(described_class.new(conversation).at).to be_within(1.second).of(inicio + 30.minutes)
      end
    end

    describe Crm::Conversations::LastTurns do
      def turno = described_class.for(card.id => [conversation.id])[card.id]

      it 'a ligação atendida depois da pergunta responde o cliente' do
        mensagem(:incoming, 'quero cotar', 0)
        expect(turno.customer_waiting).to be(true)

        ligacao(10)
        expect(turno).to have_attributes(customer_waiting: false)
        expect(turno.last_message_at).to be_within(1.second).of(inicio + 10.minutes)
      end

      it 'com a passagem para pessoa pendente, só a ligação atendida por gente tira o cliente da espera' do
        conversation.update!(additional_attributes: { ConversationBotHandoff::BOT_HANDOFF_WAITING_SINCE_KEY => inicio.iso8601 })
        mensagem(:incoming, 'quero falar com uma pessoa', 0)
        ligacao(10, atendida: :ia)
        expect(turno.customer_waiting).to be(true)

        ligacao(20)
        expect(turno.customer_waiting).to be(false)

        # A resposta da pessoa não sai da janela por causa das ligações da agente depois dela, por mais que sejam.
        (31..(31 + described_class::MAX_LIGACOES)).each { |minuto| ligacao(minuto, atendida: :ia) }
        expect(turno.customer_waiting).to be(false)

        # Nem a ligação do cliente que ninguém atendeu depois da resposta: ela reabre a espera.
        ligacao(30, atendida: false)
        expect(turno.customer_waiting).to be(true)
        expect(turno.waiting_since).to be_within(1.second).of(inicio + 30.minutes)
      end

      it 'sem passagem pendente, a ligação atendida pela agente de IA responde, como a mensagem dela' do
        mensagem(:incoming, 'quero cotar', 0)
        ligacao(10, atendida: :ia)

        expect(turno.customer_waiting).to be(false)
      end

      it 'a nossa ligação que o cliente não atendeu não esconde a atendida antes dela' do
        mensagem(:incoming, 'quero cotar', 0)
        ligacao(10)
        (20..25).each { |minuto| ligacao(minuto, atendida: false, direction: :outgoing) }
        (26..30).each { |minuto| ligacao(minuto, atendida: false, direction: :outgoing, status: 'completed') }

        expect(turno.customer_waiting).to be(false)
      end

      it 'a ligação da API oficial: atendida responde o cliente; o cartão não é a última fala dele (#3759)' do
        mensagem(:incoming, 'quero cotar', 0)
        ligacao(10, cartao: true)
        expect(turno.customer_waiting).to be(false)

        ligacao(20, atendida: false, cartao: true)
        expect(turno.customer_waiting).to be(true)
        expect(turno.waiting_since).to be_within(1.second).of(inicio + 20.minutes)
      end

      it 'a ligação do cliente que ninguém atendeu é a vez dele' do
        mensagem(:incoming, 'quero cotar', 0)
        mensagem(:outgoing, 'já te mando', 5, sender: admin)
        expect(turno.customer_waiting).to be(false)

        ligacao(10, atendida: false)
        expect(turno.customer_waiting).to be(true)
        expect(turno.waiting_since).to be_within(1.second).of(inicio + 10.minutes)
      end
    end

    describe Crm::Ai::OptOutClassifier do
      it 'quando a resposta é uma ligação, o que vai ao modelo é o que o cliente disse nela' do
        linha = ligacao(0)

        expect(described_class.new(account: account, message: linha).send(:input)[:reply]).to eq(do_cliente_da_ligacao)
      end

      it 'sem resumo, vão só as falas do cliente, nunca a do atendente' do
        falas = [{ 'lado' => 'agente', 'texto' => 'quer parar de receber nossas mensagens?' }, { 'lado' => 'cliente', 'texto' => 'não, pode mandar' }]
        linha = ligacao(0, meta: { 'falas' => falas }, atendida: :ia)

        expect(described_class.new(account: account, message: linha).send(:input)[:reply]).to eq('Últimas falas: "Cliente: não, pode mandar"')
      end
    end

    describe 'travas do fato novo (FecharCard, NaoENegocio, MovimentoDaAutomacao)' do
      before { ligacao(10) }

      it 'a ligação que terminou depois da leitura deixa a decisão velha' do
        [Crm::Ai::FecharCard, Crm::Ai::NaoENegocio].each do |trava|
          expect(trava.new(card: card, decisao: {}, lido_em: inicio + 12.minutes).send(:mensagem_nova?)).to be(true)
          expect(trava.new(card: card, decisao: {}, lido_em: inicio + 20.minutes).send(:mensagem_nova?)).to be(false)
        end
        expect(Crm::Ai::MovimentoDaAutomacao.new(card).send(:mensagem_nova_depois?, inicio + 12.minutes)).to be(true)
        expect(Crm::Ai::MovimentoDaAutomacao.new(card).send(:mensagem_nova_depois?, inicio + 20.minutes)).to be(false)
      end
    end

    describe 'os leitores da automação e do agente com a ligação ainda tocando' do
      it 'a ligação não é a última fala do cliente nem mensagem nova no meio do turno' do
        mensagem(:outgoing, 'olá', 0, sender: admin)
        ligacao(40, status: 'ringing')
        executor = Class.new do
          include Autonomia::Automacao::RitmoNoExecutor
          attr_accessor :contexto
        end.new
        executor.contexto = instance_double(Autonomia::Automacao::Contexto, conversa: conversation)
        recebidas = Autonomia::Automacao::Resposta.allocate.send(:do_cliente, contact, admin)

        expect(executor.send(:cliente_esperando_resposta?, { 'tipo' => 'mensagem' })).to be(false)
        expect(recebidas).to be_empty
        expect(Autonomia::Agents::Operate::LeituraNoTurno.allocate.tap { it.instance_variable_set(:@conversation, conversation) }
                 .tap { it.instance_variable_set(:@piso, 0) }.send(:proximas)).to be_empty
      end
    end

    describe 'travas do fato novo com a ligação ainda tocando' do
      it 'a linha da ligação que ainda toca não é fato novo' do
        ligacao(40, status: 'ringing')

        expect(Crm::Ai::FecharCard.new(card: card, decisao: {}, lido_em: inicio + 30.minutes).send(:mensagem_nova?)).to be(false)
        expect(Crm::Ai::MovimentoDaAutomacao.new(card).send(:mensagem_nova_depois?, inicio + 30.minutes)).to be(false)
        expect(Crm::Ai::EvidenciaDaEtapa.new(stage: pipeline.stages.first).send(:mensagem_nova?, card, inicio + 30.minutes,
                                                                                inicio + 1.hour)).to be(false)
      end
    end
  end

  context 'with a linha do WAHA (atividade)' do
    it_behaves_like 'os leitores da ligação'
  end

  context 'with o cartão da API oficial (voice_call, #3759)' do
    let(:cartao) { true }

    it_behaves_like 'os leitores da ligação'
  end
end
