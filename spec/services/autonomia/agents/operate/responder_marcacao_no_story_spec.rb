require 'rails_helper'

# #4011: a pessoa marcou a empresa num story dela. Com a flag, o modelo declara o que a marcação é, e o servidor decide: agradecer uma
# vez por dia, passar a reclamação para a equipe junto com a fala, ou deixar a nota. O Answerer e o PromptBuilder são os de verdade: só
# o cliente da IA é dublado.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { create(:account, locale: 'pt_BR', internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina Lopes') }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: nil) }
  let(:agent) { criar_principal(account) }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:link) { 'https://www.example.com/marcacao' }
  let(:regras) { Autonomia::Agents::Operate::MarcacaoNoStory::Regras }
  let(:pedidos) { [] }
  let(:resposta) { { reply: 'Obrigada por marcar a gente!', marcacao_no_story: 'elogio' } }
  let(:notas_do_produto) { I18n.t('conversations.messages.story_mention', locale: :pt_BR, name: 'Ana', deep_interpolation: true) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'true') { example.run }
  end

  before do
    account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
    account.disable_features!('agente_so_informa')
    inbox.add_members([marina.id])
    conversation.update!(ai_assignee: agent_bot)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: { confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false }
        .merge(resposta).to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    abre
    online
  end

  def online(*users)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(users.to_h { |user| [user.id.to_s, 'online'] })
  end

  def abre(tipo: 'image/png')
    stub_request(:get, link).to_return(status: 200, body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Content-Type' => tipo })
  end

  # O "digitando" da entrega em pedaços, e só ele: qualquer outro envio ao Instagram segue barrado.
  def aceita_o_digitando
    %w[typing_on typing_off].each do |acao|
      stub_request(:post, "https://graph.instagram.com/v22.0/#{inbox.channel.instagram_id}/messages")
        .with(query: { access_token: inbox.channel.access_token },
              body: { recipient: { id: conversation.contact_inbox.source_id }, sender_action: acao })
        .to_return(status: 200, body: '{}')
    end
  end

  def escreve(texto, **extras)
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming, content: texto, **extras)
  end

  # Como o builder grava a menção (Messages::Messenger::MessageBuilder#marcar_mencao).
  def marca(**extras)
    escreve('ana mencionou você no story: ', content_attributes: { image_type: 'story_mention' }, **extras).tap do |mensagem|
      mensagem.attachments.create!(account: account, file_type: :story_mention, external_url: link)
    end
  end

  def responder(mensagem, posse: nil)
    described_class.new(conversation: Conversation.find(conversation.id), agent_inbox: agent_inbox, reply_to_message_id: mensagem.id,
                        posse: posse).perform
  end

  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing).pluck(:content)
  def notas = conversation.messages.reload.where(private: true).pluck(:content)
  def valor_de(mensagem) = mensagem.reload.content_attributes['marcacao_no_story']
  def contexto = pedidos.last[:input].select { |item| item[:role] == 'developer' }.to_json
  def propriedades = pedidos.last[:schema][:schema][:properties]

  it 'elogio: agradece, sem nota e sem passar', :aggregate_failures do
    mencao = marca

    expect(responder(mencao).status).to eq(:replied)

    expect(contexto).to include(regras::VIU, 'imagem 1 deste turno')
    expect(contexto).not_to include(regras::NAO_VIU, regras::ESCREVEU)
    expect(propriedades[:marcacao_no_story][:enum]).to eq(%w[elogio reclamacao em_duvida])
    expect(pedidos.last[:schema][:schema][:required]).to include('marcacao_no_story')
    expect(publicas).to eq(['Obrigada por marcar a gente!'])
    expect(notas).to be_empty
    expect(conversation.reload).not_to be_bot_handoff_waiting
    expect(valor_de(mencao)).to eq('elogio')
  end

  it 'sem a flag, o schema e o contexto são os de antes', :aggregate_failures do
    account.disable_features!('agente_sabe_quem_fala')
    mencao = marca

    responder(mencao)

    expect(propriedades).not_to have_key(:marcacao_no_story)
    expect(pedidos.last[:schema][:name]).not_to include('marcacao')
    expect(contexto).not_to include(regras::ABERTURA)
    expect(valor_de(mencao)).to be_nil
  end

  it 'elogio calado pela instrução não conta como agradecimento do dia', :aggregate_failures do
    resposta[:reply] = described_class::SILENCE_TOKEN
    calada = marca
    responder(calada)
    expect(valor_de(calada)).to be_nil

    resposta[:reply] = 'Obrigada por marcar a gente!'
    responder(marca)

    expect(publicas).to eq(['Obrigada por marcar a gente!'])
  end

  it 'na entrega em pedaços, a marca só entra quando o primeiro sai', :aggregate_failures do
    aceita_o_digitando
    mencao = marca
    with_modified_env(AI_HUMANIZE_DELIVERY: 'true') do
      responder(mencao)
      expect(publicas).to be_empty
      expect(valor_de(mencao)).to be_nil

      perform_enqueued_jobs(only: Autonomia::Agents::Operate::ChunkedDeliveryJob)
    end

    expect(publicas).to eq(['Obrigada por marcar a gente!'])
    expect(valor_de(mencao)).to eq('elogio')
  end

  it 'o turno que já tinha resposta não troca o valor nem deixa nota', :aggregate_failures do
    mencao = marca
    stub_request(:get, link).to_return do
      create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, sender: agent_bot,
                       content: 'Obrigada!', content_attributes: { autonomia_agent_id: agent.id, autonomia_reply_to_message_id: mencao.id })
      { status: 500 }
    end

    responder(mencao)

    expect(publicas).to eq(['Obrigada!'])
    expect(valor_de(mencao)).to be_nil
    expect(notas).to be_empty
  end

  it 'a marcação que a pessoa apagou no Instagram não é tratada', :aggregate_failures do
    apagada = marca
    apagada.attachments.destroy_all
    apagada.update!(content: 'Esta mensagem foi apagada', deleted: true)

    responder(escreve('Oi'))

    expect(contexto).not_to include(regras::ABERTURA)
    expect(notas).to be_empty
  end

  it 'a repetida libera o comparativo que uma fala anterior segurou' do
    responder(marca)
    allow(Autonomia::Agents::Operate::ComparativoSegurado).to receive(:decidir_depois)

    segunda = marca
    responder(segunda)

    expect(Autonomia::Agents::Operate::ComparativoSegurado).to have_received(:decidir_depois).with(anything, agent, segunda.id)
  end

  it 'com a espera da fala desligada, a marcação de antes da saudação não vira nota de story não visto', :aggregate_failures do
    agent.update!(config: agent.config.to_h.merge('conversa_espera_a_fala' => false))
    marca
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :template, content: 'Olá!')

    responder(escreve('Oi'))

    expect(contexto).not_to include(regras::ABERTURA)
    expect(notas).to be_empty
  end

  it 'o valor que outro turno gravou enquanto a IA respondia não é trocado' do
    mencao = marca
    stub_request(:get, link).to_return do
      Autonomia::Agents::Operate::MarcacaoNoStory.gravar([Message.find(mencao.id)], 'marcacao_no_story' => 'reclamacao')
      { status: 200, body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Content-Type' => 'image/png' } }
    end

    responder(mencao)

    expect(valor_de(mencao)).to eq('reclamacao')
  end

  it 'de story em vídeo, o agente sabe que tem só a fala', :aggregate_failures do
    mencao = marca
    mencao.attachments.first.update!(meta: { 'transcribed_text' => 'amei o atendimento' })

    responder(mencao)

    expect(contexto).to include(regras::VIU, regras::OUVIU, 'só a fala do vídeo')
    expect(contexto).not_to include(regras::NAO_VIU)
    expect(contexto).not_to include('não abriu')
  end

  it 'sem marcação no turno, o schema é o de antes', :aggregate_failures do
    responder(escreve('Oi'))

    expect(propriedades).not_to have_key(:marcacao_no_story)
    expect(contexto).not_to include(regras::ABERTURA)
  end

  describe 'a segunda marcação do dia' do
    before { responder(marca) }

    it 'elogio de novo: o agente olha, mas não agradece outra vez', :aggregate_failures do
      segunda = marca

      expect(responder(segunda).status).to eq(:silenced)

      expect(pedidos.size).to eq(2)
      expect(contexto).to include(regras::JA_AGRADECEU)
      expect(publicas.size).to eq(1)
      expect(notas).to be_empty
      expect(valor_de(segunda)).to eq('elogio')
    end

    it 'com pergunta escrita, a resposta sai' do
      marca

      responder(escreve('Dá para trocar por um P?'))

      expect(publicas.size).to eq(2)
    end

    it 'no dia seguinte, agradece de novo' do
      travel_to(1.day.from_now) { responder(marca) }

      expect(publicas.size).to eq(2)
    end
  end

  describe 'reclamação' do
    let(:resposta) { { reply: 'Sinto muito pela demora. Passei para a nossa equipe.', marcacao_no_story: 'reclamacao' } }

    it 'o PDF do cartão `antes` vai para o canal antes da fala' do
      ordem = []
      cartoes = Autonomia::Agents::Operate::CartoesAntesDaFala
      allow(cartoes).to receive(:antes).and_return([{ 'tipo' => 'x', 'token' => 't' }])
      allow(cartoes).to receive(:postar!) do
        ordem << publicas.size
        nil
      end
      allow(cartoes).to receive(:esperar_no_turno)

      responder(marca)

      expect(ordem + [publicas.size]).to eq([0, 1])
    end

    it 'com alguém online: fala, passa e deixa a nota, e o cliente continua esperando', :aggregate_failures do
      online(marina)

      expect(responder(marca).status).to eq(:replied)

      expect(publicas).to eq([resposta[:reply]])
      expect(conversation.reload.assignee).to eq(marina)
      expect(conversation.waiting_since).to be_present
      expect(notas).to eq([notas_do_produto[:complaint_note]])
      expect(agent.events.handed_off.count).to eq(1)
    end

    it 'com ninguém online: fala, e a conversa fica à espera de uma pessoa', :aggregate_failures do
      responder(marca)

      expect(publicas).to eq([resposta[:reply]])
      expect(conversation.reload).to be_bot_handoff_waiting
      expect(conversation.waiting_since).to be_present
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'a fala é gravada antes de a passagem sair' do
      falas_na_passagem = nil
      allow_any_instance_of(Conversation).to receive(:dispatch_bot_handoff_event) { falas_na_passagem = publicas } # rubocop:disable RSpec/AnyInstance

      responder(marca)

      expect(falas_na_passagem).to eq([resposta[:reply]])
    end

    it 'sem robô no nome da conversa, passa do mesmo jeito', :aggregate_failures do
      conversation.update!(ai_assignee: nil)

      responder(marca)

      expect(conversation.reload).to be_bot_handoff_waiting
      expect(conversation.ai_assignee).to eq(agent_bot)
    end

    it 'com `agente_so_informa`, passa direto e não registra o aviso', :aggregate_failures do
      account.enable_features!('agente_so_informa')
      online(marina)
      resposta[:should_handoff] = true

      responder(marca)

      expect(conversation.reload.assignee).to eq(marina)
      expect(agent.events.avisou_que_chama_alguem).to be_empty
      expect(agent.events.handed_off.count).to eq(1)
    end

    it 'a conversa já esperava uma pessoa: fala e nota, sem segunda passagem', :aggregate_failures do
      conversation.bot_handoff!

      responder(marca)

      expect(publicas).to eq([resposta[:reply]])
      expect(notas).to eq([notas_do_produto[:complaint_note]])
      expect(agent.events.handed_off).to be_empty
      expect(conversation.reload).to be_bot_handoff_waiting
    end

    it 'a passagem falhou: a fala não sai, a nota sai, e o erro vai para o rastreador', :aggregate_failures do
      rastreador = instance_double(ChatwootExceptionTracker, capture_exception: nil)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_raise(ActiveRecord::StatementInvalid) # rubocop:disable RSpec/AnyInstance

      expect(responder(marca).status).to eq(:silenced)

      expect(publicas).to be_empty
      expect(notas).to eq([notas_do_produto[:complaint_note]])
      expect(rastreador).to have_received(:capture_exception)
    end

    it 'a equipe respondeu durante a IA: nem fala, nem nota, nem passagem', :aggregate_failures do
      Autonomia::Agents::Fase2.ligar!(account)
      mencao = marca
      stub_request(:get, link).to_return do
        create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, sender: marina, content: 'Oi, Ana!')
        { status: 200, body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Content-Type' => 'image/png' } }
      end

      responder(mencao)

      expect(contexto).to include(regras::VIU)
      expect(publicas).to eq(['Oi, Ana!'])
      expect(notas).to be_empty
      expect(valor_de(mencao)).to be_nil
      expect(agent.events.handed_off).to be_empty
    end

    it 'sem fala, com o sinal de silêncio: passa e deixa a nota', :aggregate_failures do
      resposta[:reply] = described_class::SILENCE_TOKEN

      expect(responder(marca).status).to eq(:silenced)

      expect(publicas).to be_empty
      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'sem fala, e outro turno já tinha respondido: nem passagem, nem nota, nem marca', :aggregate_failures do
      resposta[:reply] = described_class::SILENCE_TOKEN
      mencao = marca
      stub_request(:get, link).to_return do
        create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, sender: agent_bot,
                         content: 'Oi!', content_attributes: { autonomia_agent_id: agent.id, autonomia_reply_to_message_id: mencao.id })
        { status: 200, body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Content-Type' => 'image/png' } }
      end

      responder(mencao)

      expect(conversation.reload).not_to be_bot_handoff_waiting
      expect(notas).to be_empty
      expect(valor_de(mencao)).to be_nil
    end

    it 'sem fala, e alguém respondeu na hora de passar: nem passagem, nem nota, nem marca', :aggregate_failures do
      Autonomia::Agents::Fase2.ligar!(account)
      resposta[:reply] = described_class::SILENCE_TOKEN
      allow_any_instance_of(described_class).to receive(:passar_sem_fala).and_wrap_original do |original, *args| # rubocop:disable RSpec/AnyInstance
        create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :outgoing, sender: marina, content: 'Oi, Ana!')
        original.call(*args)
      end
      mencao = marca

      responder(mencao)

      expect(publicas).to eq(['Oi, Ana!'])
      expect(conversation.reload).not_to be_bot_handoff_waiting
      expect(notas).to be_empty
      expect(valor_de(mencao)).to be_nil
    end

    it 'sem fala e sem robô no nome da conversa, passa do mesmo jeito', :aggregate_failures do
      conversation.update!(ai_assignee: nil)
      resposta[:reply] = ''

      responder(marca)

      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'resposta vazia: passou para a equipe, então o turno não é solto para outro responder', :aggregate_failures do
      Autonomia::Agents::Fase2.ligar!(account)
      allow(Autonomia::Agents::Operate::PosseDoTurno).to receive(:soltar)
      resposta[:reply] = ''

      responder(marca, posse: 'job-1')

      expect(conversation.reload).to be_bot_handoff_waiting
      expect(Autonomia::Agents::Operate::PosseDoTurno).not_to have_received(:soltar)
    end

    it 'sem fala e a passagem falhou: a nota sai, o turno é solto, e o erro vai para o rastreador', :aggregate_failures do
      Autonomia::Agents::Fase2.ligar!(account)
      allow(Autonomia::Agents::Operate::PosseDoTurno).to receive(:soltar)
      rastreador = instance_double(ChatwootExceptionTracker, capture_exception: nil)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_raise(ActiveRecord::StatementInvalid) # rubocop:disable RSpec/AnyInstance
      resposta[:reply] = described_class::SILENCE_TOKEN
      mencao = marca

      responder(mencao, posse: 'job-1')

      expect(valor_de(mencao)).to be_nil
      expect(notas).to eq([notas_do_produto[:complaint_note]])
      expect(Autonomia::Agents::Operate::PosseDoTurno).to have_received(:soltar).with(conversation.id, mencao.id, agent_inbox.id, 'job-1')
      expect(rastreador).to have_received(:capture_exception)
    end

    it 'um vídeo já tratado no mesmo turno não toma a vaga do que reclama', :aggregate_failures do
      tratada, nova = %w[amei quebrou].map do |fala|
        marca.tap { |mencao| mencao.attachments.first.update!(meta: { 'transcribed_text' => fala }) }
      end
      tratada.update!(content_attributes: tratada.content_attributes.merge('marcacao_no_story' => 'elogio'))

      responder(nova)

      expect(valor_de(nova)).to eq('reclamacao')
      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'depois de um agradecimento no mesmo dia, a reclamação não some' do
      resposta[:marcacao_no_story] = 'elogio'
      responder(marca)
      resposta[:marcacao_no_story] = 'reclamacao'

      responder(marca)

      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end
  end

  describe 'em dúvida' do
    let(:resposta) { { reply: 'Vi o seu story! Estou por aqui.', marcacao_no_story: 'em_duvida' } }

    it 'com `agente_so_informa`: fala, deixa a nota e registra o aviso, sem passar', :aggregate_failures do
      account.enable_features!('agente_so_informa')

      responder(marca)

      expect(publicas).to eq([resposta[:reply]])
      expect(notas).to eq([notas_do_produto[:unsure_note]])
      expect(agent.events.avisou_que_chama_alguem.count).to eq(1)
      expect(conversation.reload).not_to be_bot_handoff_waiting
    end

    it 'sem ela, passa mesmo que o modelo tenha esquecido', :aggregate_failures do
      responder(marca)

      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:unsure_note]])
    end

    it 'a passagem falhou: a fala, que não promete a equipe, sai do mesmo jeito', :aggregate_failures do
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_raise(ActiveRecord::StatementInvalid) # rubocop:disable RSpec/AnyInstance

      responder(marca)

      expect(publicas).to eq([resposta[:reply]])
      expect(notas).to eq([notas_do_produto[:unsure_note]])
    end

    it 'com a entrega em pedaços e alguém online, a fala sai antes de a pessoa receber a conversa', :aggregate_failures do
      online(marina)

      with_modified_env(AI_HUMANIZE_DELIVERY: 'true') { responder(marca) }

      expect(publicas).to eq([resposta[:reply]])
      expect(conversation.reload.assignee).to eq(marina)
      expect(notas).to eq([notas_do_produto[:unsure_note]])
    end

    it 'valor fora da lista vale como dúvida' do
      resposta[:marcacao_no_story] = 'outro'

      responder(marca)

      expect(notas).to eq([notas_do_produto[:unsure_note]])
    end
  end

  describe 'quando não dá para ver' do
    let(:resposta) { { reply: 'Vi que você marcou a gente!', marcacao_no_story: 'em_duvida', should_handoff: true } }

    it 'fala uma vez, deixa a nota e a conversa fica com o agente', :aggregate_failures do
      stub_request(:get, link).to_return(status: 500)
      primeira = marca

      responder(primeira)
      responder(marca)

      expect(contexto).to include(regras::NAO_VIU)
      expect(contexto).not_to include(regras::VIU)
      expect(publicas).to eq([resposta[:reply]])
      expect(notas).to eq([notas_do_produto[:not_seen_note]] * 2)
      expect(conversation.reload).not_to be_bot_handoff_waiting
      expect(valor_de(primeira)).to eq('nao_viu')
    end

    it 'depois de uma reclamação no mesmo dia, a frase sai' do
      primeira = marca
      primeira.update!(content_attributes: primeira.content_attributes.merge('marcacao_no_story' => 'reclamacao'))
      stub_request(:get, link).to_return(status: 500)

      responder(marca)

      expect(publicas).to eq([resposta[:reply]])
    end

    it 'o story já saiu do ar: sem nota' do
      stub_request(:get, link).to_return(status: 404)

      responder(marca)

      expect(notas).to be_empty
    end

    it 'a reclamação escrita junto vale, mesmo sem o story', :aggregate_failures do
      stub_request(:get, link).to_return(status: 500)
      resposta[:marcacao_no_story] = 'reclamacao'
      marca

      responder(escreve('Olha o estado em que chegou'))

      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'a reclamação escrita enquanto o agente respondia também vale', :aggregate_failures do
      stub_request(:get, link).to_return(status: 500)
      resposta.merge!(reply: 'Sinto muito. Passei para a nossa equipe.', marcacao_no_story: 'reclamacao')
      mencao = marca
      allow_any_instance_of(Autonomia::Agents::Tools::Delivery) # rubocop:disable RSpec/AnyInstance
        .to receive(:lidas_no_turno).and_return([mencao.id, mencao.id + 1])

      responder(mencao)

      expect(publicas).to eq([resposta[:reply]])
      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas).to eq([notas_do_produto[:complaint_note]])
    end

    it 'a equipe já tinha a nota de story não visto, e era uma reclamação: a nota urgente sai', :aggregate_failures do
      mencao = marca
      mencao.update!(content_attributes: mencao.content_attributes.merge('marcacao_no_story_nota' => 'not_seen_note'))
      resposta.merge!(reply: 'Sinto muito. Passei para a nossa equipe.', marcacao_no_story: 'reclamacao')

      responder(mencao)

      expect(notas).to eq([notas_do_produto[:complaint_note]])
      expect(mencao.reload.content_attributes['marcacao_no_story_nota']).to eq('complaint_note')
    end

    it 'a IA falhou: nada é postado, a nota sai uma vez, e a marcação segue sem valor', :aggregate_failures do
      cliente = instance_double(Crm::Ai::ResponsesClient)
      allow(cliente).to receive(:create_with_tool_executor).and_raise(Crm::Ai::ResponsesClient::Error)
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
      mencao = marca

      2.times { responder(mencao) }

      expect(publicas).to be_empty
      expect(notas).to eq([notas_do_produto[:not_seen_note]])
      expect(valor_de(mencao)).to be_nil
    end
  end

  it 'marcou, perguntou, e o agente chamou a equipe: a nota diz que ela espera', :aggregate_failures do
    resposta.merge!(reply: 'O tamanho M eu confirmo com a equipe.', should_handoff: true)
    marca

    responder(escreve('Tem no M?'))

    expect(contexto).to include(regras::ESCREVEU)
    expect(notas).to eq([notas_do_produto[:with_message_note]])
  end

  describe 'pessoa próxima' do
    let(:assunto) { instance_double(Autonomia::Agents::Operate::AssuntoComPessoaProxima, da_empresa?: true) }

    before do
      contact.update!(relacao: :proxima, relacao_marcada_em: 1.day.ago, relacao_marcada_por_id: marina.id)
      allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:new).and_return(assunto)
      online(marina)
    end

    it 'só marcou: passa a quem marcou a pessoa, sem gastar com o modelo', :aggregate_failures do
      expect(responder(marca)).to have_attributes(status: :skipped, error: 'pessoa_proxima')

      expect(assunto).not_to have_received(:da_empresa?)
      expect(pedidos).to be_empty
      expect(publicas).to be_empty
      expect(conversation.reload.assignee).to eq(marina)
      expect(notas.size).to eq(1)
    end

    it 'só marcou, numa conversa sem robô no nome: passa do mesmo jeito', :aggregate_failures do
      conversation.update!(ai_assignee: nil)

      responder(marca)

      expect(conversation.reload.assignee).to eq(marina)
      expect(notas.size).to eq(1)
    end

    it 'marcou e escreveu: a pergunta continua', :aggregate_failures do
      marca

      responder(escreve('Quanto custa?'))

      expect(assunto).to have_received(:da_empresa?)
      expect(publicas.size).to eq(1)
    end
  end
end
