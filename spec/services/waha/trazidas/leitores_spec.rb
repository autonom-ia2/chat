require 'rails_helper'

# #3326 — quem procura "a última mensagem" ou "as que chegaram depois" pelo número. A mensagem trazida tem número novo e data
# antiga: cada leitor tem de responder, depois da importação, o mesmo que respondia antes dela.
RSpec.describe 'Leitores da última mensagem, depois de uma importação' do # rubocop:disable RSpec/DescribeClass
  include_context 'with caixa que voltou'

  let(:contato) { contato_da_caixa }
  let(:conversa) { conversa_da_caixa(contato) }
  let(:robo) { create(:agent_bot, account: account) }
  let(:trazida) { trazida_em_andamento }
  let(:ontem) { agora - 1.day }

  # Hoje, ao vivo: o cliente escreveu, a equipe respondeu, e o cliente escreveu de novo.
  let!(:primeira) { ao_vivo(conversa, :incoming, hora: agora - 50.minutes, content: 'Quero renovar o seguro') }
  let!(:resposta) { ao_vivo(conversa, :outgoing, hora: agora - 49.minutes, content: 'Qual é a placa?') }
  let!(:ultima) { ao_vivo(conversa, :incoming, hora: agora - 1.minute, content: 'Já mando') }

  # Depois, ontem entra pela importação: uma recebida com foto e uma nossa, as duas com número maior que o de hoje.
  def importar!
    foto = Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png')
    entraram = [gravar(trazida, do_historico('L1', hora: ontem, texto: 'Mensagem de ontem'), arquivos: [foto]),
                gravar(trazida, do_historico('L2', hora: ontem + 1.minute, texto: 'Resposta de ontem', nossa: true))].map(&:mensagem)
    expect(entraram).to all(have_attributes(conversation_id: conversa.id, id: be > ultima.id))
  end

  def expect_igual_antes_e_depois
    antes = yield
    importar!
    expect(yield).to eq(antes)
    antes
  end

  describe 'CRM' do
    let(:card) do
      funil, etapa = create_crm_pipeline(account: account, user: dono)
      account.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Pedido', contact: contato, primary_conversation: conversa,
                                currency: 'BRL')
    end

    it 'a régua do follow-up conta da última mensagem ao vivo' do
      expect(expect_igual_antes_e_depois { Crm::FollowUps::CadenceAnchor.new(conversa).at }).to eq(ultima.created_at)
    end

    it 'o follow-up automático só começa com troca de verdade, sem somar a importada' do
      planejador = Crm::FollowUps::AutoFollowupPlanner.new(pipeline: card.pipeline)
      expect(expect_igual_antes_e_depois { planejador.send(:sufficient_two_way_exchange?, conversa) }).to be(false)
    end

    it 'o follow-up automático parte de quem falou por último ao vivo' do
      planejador = Crm::FollowUps::AutoFollowupPlanner.new(pipeline: card.pipeline)
      expect(expect_igual_antes_e_depois { planejador.send(:last_message_role, conversa) }).to eq('customer')
    end

    it 'três dias depois, o follow-up automático não começa em quem só tem histórico' do
      canal.enable_whatsapp_api_campaigns!
      ligado = { 'enabled' => true, 'intervals_hours' => [20, 72], 'max_touches' => 2, 'quiet_hours' => { 'start' => 0, 'end' => 24 } }
      card.pipeline.update!(metadata: { 'ai' => { 'auto_followup' => ligado } })
      so_historico = conversa_da_caixa(contato_da_caixa(quem: '5511900000077@c.us'))
      4.times do |i|
        gravar(trazida, do_historico("N#{i}", hora: ontem + i.minutes, quem: '5511900000077@c.us', nossa: i.odd?))
      end
      card.update!(contact: so_historico.contact, primary_conversation: so_historico)
      terminar(trazida)

      travel_to(agora + 3.days)
      expect(Crm::FollowUps::AutoFollowupPlanner.new(pipeline: card.pipeline).perform).to eq(0)

      # A mesma troca, ao vivo, começa o follow-up.
      4.times { |i| ao_vivo(so_historico, i.odd? ? :outgoing : :incoming, hora: agora + i.minutes) }
      expect(Crm::FollowUps::AutoFollowupPlanner.new(pipeline: card.pipeline).perform).to eq(1)
    end

    it 'o resumo pago da conversa não é refeito por causa do histórico' do
      resumo = -> { Crm::Ai::ConversationSummarizer.new(card: card).send(:source_message_id) }
      expect(expect_igual_antes_e_depois(&resumo)).to eq(ultima.id)
    end

    it 'o follow-up em andamento continua vendo que o cliente respondeu' do
      retorno = instance_double(Crm::FollowUp, card: card, conversation: conversa, created_at: agora - 2.hours)
      achada = expect_igual_antes_e_depois { Crm::FollowUps::AutoFollowupRunner.new(follow_up: retorno).send(:new_customer_reply) }
      expect(achada).to eq(ultima)
    end

    it 'a IA do funil lê as últimas ao vivo, e a última fala da equipe é a de hoje' do
      expect_igual_antes_e_depois do
        contexto = Crm::Ai::ContextBuilder.new(card: card, janela: :avaliacao)
        [contexto.send(:recent_records).map(&:id), contexto.send(:last_human_agent_at)]
      end
    end

    it 'a foto importada não vai para a leitura paga: nem na avaliação, nem na rajada, nem na releitura' do
      Crm::InboxSetting.create!(account: account, inbox: caixa, crm_enabled: true)
      allow(Crm::Ai::LeitorDeMidia).to receive_messages(ligada?: true, ler_em_linha: nil)
      enriquecedor = Crm::Ai::MediaEnricher.new(card: card)

      expect_igual_antes_e_depois do
        [enriquecedor.send(:pending_attachments).map(&:id), Crm::Ai::RelerMidiaPendenteJob.new.send(:candidatas, account, nil).pluck(:id)]
      end
      nova = ao_vivo(conversa, :incoming, hora: agora)
      Crm::Ai::LeitorDeMidia.ler_a_rajada(conversa, nova)

      expect(Crm::Ai::LeitorDeMidia).not_to have_received(:ler_em_linha)
    end

    it 'a IA de assunto continua tratando a última mensagem ao vivo' do
      identificador = instance_double(Crm::Subjects::Identifier, perform: nil)
      allow(Crm::Config).to receive(:enabled?).and_return(true)
      allow(Crm::Subjects::Identifier).to receive(:new).and_return(identificador)
      importar!

      Crm::Subjects::IdentifyJob.perform_now(conversa.id, ultima.id)

      expect(identificador).to have_received(:perform)
    end

    it 'o pedido para parar é lido com a última que a equipe mandou hoje' do
      importar!
      parar = ao_vivo(conversa, :incoming, hora: agora, content: 'Parem')
      expect(Crm::Ai::OptOutClassifier.new(account: account, message: parar).send(:previous_outgoing)).to eq('Qual é a placa?')
    end

    it 'a passagem guarda a última mensagem ao vivo do cliente' do
      expect(expect_igual_antes_e_depois { Crm::Passagens.ultima_do_cliente(conversa) }).to eq(ultima.id)
    end

    it 'quem escreve ao vivo numa conversa que só tinha histórico ainda está abrindo a conversa' do
      outro = contato_da_caixa(quem: '5511900000077@c.us')
      so_historico = conversa_da_caixa(outro)
      gravar(trazida, do_historico('O1', hora: ontem, quem: '5511900000077@c.us'))
      nova = ao_vivo(so_historico, :incoming, hora: agora)

      expect(so_historico.messages.count).to eq(2)
      expect(Crm::Conversations::OutroCanal.new(conversation: so_historico, message: nova).send(:abriu_a_conversa?)).to be(true)
    end
  end

  describe 'agentes de IA' do
    it 'o agente não lê a importada no meio do turno' do
      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      leitura = Autonomia::Agents::Operate::LeituraNoTurno.new(conversation: conversa, agent: nil, delivery: entrega, ancora: ultima.id,
                                                               &:content)
      expect(expect_igual_antes_e_depois { leitura.send(:proximas) }).to eq([])
    end

    it 'o agente não relê a foto do histórico como se fosse do pedido de agora' do
      importar!
      nova = ao_vivo(conversa, :incoming, hora: agora)
      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: nova.id)

      expect(Autonomia::Agents::Specialists::Materia.new(delivery: entrega).send(:ineditos, conversa)).to eq([])
      anteriores = Autonomia::Agents::Contratados::AnexosAnteriores.new(nil, agent: nil, delivery: entrega)
      expect(anteriores.send(:anteriores, conversa)).to eq([])
    end

    it 'as opções depois do áudio não são dadas como superadas' do
      audio = ao_vivo(conversa, :outgoing, hora: agora, sender: robo)
      interacao = Autonomia::Agents::Operate::InteracaoDepoisDoAudio.new(audio)
      expect(expect_igual_antes_e_depois { interacao.send(:turno_superado?) }).to be(false)
    end

    it 'o turno da mensagem que o agente não lê continua só com as de hoje' do
      expect(expect_igual_antes_e_depois { Waha::RichNative::UnsupportedTurnJob.new.send(:turn_of, conversa, ultima) }).to eq([ultima])
    end

    it 'o desempenho do agente não lê a conversa por causa do histórico' do
      ao_vivo(conversa, :outgoing, hora: agora - 30.seconds, sender: robo)
      candidatas = Autonomia::Desempenho::LeituraAutomatica::Candidatas.new(
        account: account, sujeito_type: 'robo', sujeito_id: robo.id, remetentes: [['AgentBot', robo.id]], piso: agora - 3.days, corte: agora
      )
      expect(expect_igual_antes_e_depois { candidatas.mais_antiga }).to eq(primeira.created_at)
    end

    it 'a ajuda de escrita do Captain lê as de hoje' do
      tarefa = Captain::BaseTaskService.new(account: account, conversation_display_id: conversa.display_id)
      expect(expect_igual_antes_e_depois { tarefa.send(:conversation_messages).pluck(:content) }.size).to eq(3)
    end

    it 'o Captain resume as de hoje' do
      textos = expect_igual_antes_e_depois { Captain::ConversationTranscript.new(conversation: conversa).messages.pluck(:text) }
      expect(textos).to eq(['Quero renovar o seguro', 'Qual é a placa?', 'Já mando'])
    end
  end

  describe 'Decisor' do
    let(:decisor) { instance_double(Autonomia::Decisor, leituras_efetivas: %w[ultima_mensagem]) }

    it 'pergunta sobre a última ao vivo, com as de hoje em volta' do
      lido = expect_igual_antes_e_depois do
        Autonomia::Decisores::Estado.new(conversation: conversa, leituras: %w[mensagens_com_respostas ultima_mensagem]).conversa
      end
      expect(lido[:messages].size).to eq(3)
    end

    it 'o teste antes de ligar e a conversa escolhida na tela usam a última ao vivo' do
      tela = Api::V1::Accounts::Autonomia::DecisoresController.new
      tela.instance_variable_set(:@decisor, decisor)
      allow(Crm::AnuncioDeOrigem).to receive(:ve?).and_return(false)
      teste = Autonomia::Decisores::Teste.new(decisor: decisor, conversations: [], anuncio: false)

      usadas = expect_igual_antes_e_depois do
        [teste.send(:caso, conversa), tela.send(:estado_da_conversa, conversa)].map { |estado| estado.message.id }
      end
      expect(usadas).to eq([ultima.id, ultima.id])
    end

    it 'a regra que pergunta sem mensagem de gatilho pergunta sobre a última ao vivo' do
      importar!
      regra = create(:automation_rule, account: account)

      expect { AutomationRules::ActionService.new(regra, account, conversa).send(:perguntar_ao_decisor, 0, nil) }
        .to have_enqueued_job(Autonomia::Decisores::PerguntarJob).with(regra.id, conversa.id, ultima.id, 0)
    end
  end

  describe 'automações' do
    let(:resposta_da) { Autonomia::Automacao::Resposta }
    let(:desde_anteontem) { (agora - 2.days)..(agora - 1.hour) }

    it 'a espera não conclui que o cliente ou a equipe respondeu, nem que chegou documento' do
      marco = resposta_da.marco(contato, dono)
      antes = expect_igual_antes_e_depois do
        [resposta_da.cliente_depois?(contato, marco, nil, dono), resposta_da.equipe?(conversa, desde_anteontem),
         resposta_da.documento?(conversa, desde_anteontem, dono), resposta_da.marco(contato, dono)['lido_ate']]
      end
      expect(antes).to eq([false, false, false, ultima.id])
    end

    it 'o passo que lê os anexos do cliente não lê os do histórico, nem como novos' do
      novos = { depois_de: resposta_da.marco(contato, dono), ate: { 'lido_ate' => ultima.id + 100, 'lido_em' => agora.iso8601(6),
                                                                    'lidas_na_margem' => [] } }
      lidos = expect_igual_antes_e_depois do
        [nil, novos].map { |quais| Autonomia::Automacao::AnexosDaConversa.new(conversa, novos: quais).send(:mensagens).to_a }
      end
      expect(lidos).to eq([[], []])
    end

    it 'o limite por cliente continua vendo que ele espera resposta' do
      executor = Class.new do
        include Autonomia::Automacao::RitmoNoExecutor
        attr_accessor :contexto
      end.new
      executor.contexto = instance_double(Autonomia::Automacao::Contexto, conversa: conversa)
      expect(expect_igual_antes_e_depois { executor.send(:cliente_esperando_resposta?, { 'tipo' => 'mensagem' }) }).to be(true)
    end

    it 'o passo que espera a IA de assunto espera pela última ao vivo' do
      allow(Crm::Subjects).to receive(:ligado?).and_return(true)
      allow(Crm::Subjects::Marco).to receive(:decidido_ate?).and_return(false)
      ate = expect_igual_antes_e_depois { Autonomia::Automacao::EsperaDoAssunto.ate(conversa) }
      expect(ate).to eq(ultima.created_at + Autonomia::Automacao::EsperaDoAssunto::TETO)
    end

    it 'a regra com atraso não é cancelada, e a que arma depois guarda a última ao vivo' do
      regra = AutomationRulePendingExecution
      expect(expect_igual_antes_e_depois { regra.episode_key_for(conversa, resposta) }).to eq("reply_chase:#{ultima.id}")

      nossa = ao_vivo(conversa, :outgoing, hora: agora)
      expect(regra.arm_episode_key_for(conversa, nossa)).to eq("reply_chase:#{ultima.id}")
    end
  end
end
