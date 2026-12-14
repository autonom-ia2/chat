require 'rails_helper'

RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }

  let(:agent) do
    Autonomia::Agents::Agent.create!(
      account: account, name: 'Bot', agent_type: 'custom', status: :active, enabled: true,
      instruction: 'Atenda o cliente.'
    )
  end

  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot)
  end
  let(:waiting_for_person) { { Conversation::BOT_HANDOFF_WAITING_SINCE_KEY => Time.current.iso8601 } }

  around do |example|
    with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
      example.run
    end
  end

  describe 'retrieval history for the current incoming turn' do
    let(:answerer) { instance_double(Autonomia::Agents::Answerer, answer: nil) }
    let(:responder) { described_class.new(conversation: conversation, agent_inbox: agent_inbox) }

    it 'searches with the question rewritten from the conversation while preserving the full model history' do
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'Quero analisar amostras')
      create(:message, account: account, conversation: conversation, message_type: :outgoing, content: 'Qual prazo voce prefere?')
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: '3')
      allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_return('analise de amostras com prazo de 3 dias')
      original_history = responder.send(:history)
      expect(Autonomia::Agents::Answerer).to receive(:new).with(
        hash_including(query: '3', history: original_history, retrieval_query: ['3', 'analise de amostras com prazo de 3 dias'])
      ).and_return(answerer)

      responder.send(:answer)

      expect(Autonomia::Agents::RetrievalQuery).to have_received(:reescrever) do |conversa:, mensagem:, **|
        expect(conversa.pluck(:content)).to eq(['Quero analisar amostras', 'Qual prazo voce prefere?'])
        expect(mensagem).to eq('3')
      end
      expect(original_history.last).to eq(role: 'user', content: '3')
    end

    # #3211: with conversa_espera_a_fala (on by default) the query is the whole burst; this example checks the last message.
    it 'excludes all current incoming messages from the search conversation' do
      desligar_paridade!(agent, 'conversa_espera_a_fala')
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'Como configuro o plano Equipe?')
      create(:message, account: account, conversation: conversation, message_type: :outgoing, content: 'Voce sabe importar seus usuarios?')
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'Ainda nao configurei')
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'não')
      allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever).and_return('importar usuarios no plano Equipe')
      original_history = responder.send(:history)
      expect(Autonomia::Agents::Answerer).to receive(:new).with(
        hash_including(query: 'não', history: original_history, retrieval_query: ['não', 'importar usuarios no plano Equipe'])
      ).and_return(answerer)

      responder.send(:answer)

      expect(Autonomia::Agents::RetrievalQuery).to have_received(:reescrever) do |conversa:, **|
        expect(conversa.pluck(:content)).to eq(['Como configuro o plano Equipe?', 'Voce sabe importar seus usuarios?'])
      end
      expect(original_history.last(2).pluck(:content)).to eq(['Ainda nao configurei', 'não'])
    end

    it 'does not invent prior context when the first turn contains only incoming messages' do
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: '3')
      original_history = responder.send(:history)
      expect(Autonomia::Agents::Answerer).to receive(:new).with(
        hash_including(query: '3', history: original_history, retrieval_query: ['3'])
      ).and_return(answerer)

      responder.send(:answer)

      expect(Autonomia::Agents::RetrievalQuery).not_to have_received(:reescrever)
    end

    it 'keeps a team message mapped as user in the search conversation' do
      Autonomia::Agents::Fase2.ligar!(account)
      teammate = create(:user, account: account, role: :agent)
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'Quero analisar amostras')
      create(:message, account: account, conversation: conversation, message_type: :outgoing,
                       sender: agent_bot, content: 'Qual prazo voce prefere?')
      create(:message, account: account, conversation: conversation, message_type: :outgoing,
                       sender: teammate, content: 'Estou conferindo uma nova solicitacao.')
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: '3')
      original_history = responder.send(:history)
      expect(Autonomia::Agents::Answerer).to receive(:new).with(
        hash_including(query: '3', history: original_history, retrieval_query: ['3'])
      ).and_return(answerer)

      responder.send(:answer)

      expect(Autonomia::Agents::RetrievalQuery).to have_received(:reescrever) do |conversa:, **|
        # A mensagem da equipe vai com a moldura (MolduraDaEquipe), como no histórico do modelo.
        expect(conversa.last[:role]).to eq('user')
        expect(conversa.last[:content]).to include('da equipe, escreveu ao cliente').and end_with('Estou conferindo uma nova solicitacao.')
      end
      expect(original_history[-2][:role]).to eq('user')
    end
  end

  describe 'pre-answer eligibility recheck (C4)' do
    it 'never calls the LLM when the conversation became ineligible before answering' do
      # Arrange: humano assumiu a conversa entre o debounce e o perform
      conversation.update!(assignee: create(:user, account: account, role: :agent))
      expect(Autonomia::Agents::Answerer).not_to receive(:new)

      # Act
      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert
      expect(result.status).to eq(:silenced)
    end

    it 'still calls the answerer when the conversation remains eligible' do
      # Arrange: conversa sem responsável + vínculo ativo -> elegível; IA devolve silêncio (nada a postar)
      silent = Autonomia::Agents::AnswerResult.new(
        reply: nil, confidence: 0.0, handoff: { should: false, reason: nil },
        used_knowledge: [], answered_from_knowledge: false, raw_reply: nil, error: 'ai_unavailable'
      )
      answerer = instance_double(Autonomia::Agents::Answerer, answer: silent)
      expect(Autonomia::Agents::Answerer).to receive(:new).and_return(answerer)

      # Act
      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert
      expect(result.status).to eq(:silenced)
    end
  end

  # #284 — fontes por resposta + sinal de handoff da instrução. Caminho clássico (humanização OFF).
  describe 'reply sources and handoff signal' do
    let(:knowledge) { [{ id: 7, content: 'Entregamos em 2 dias.', source: 'faq' }] }

    def stub_answer(handoff:)
      answer = Autonomia::Agents::AnswerResult.new(
        reply: 'Entregamos em 2 dias.', confidence: 0.9, handoff: handoff,
        used_knowledge: knowledge, answered_from_knowledge: true
      )
      allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: answer))
    end

    around do |example|
      with_modified_env AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
        example.run
      end
    end

    before do
      conversation.update!(ai_assignee: agent_bot)
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'prazo?')
    end

    it 'links the replied event to the posted message with the knowledge entry ids' do
      # Arrange
      stub_answer(handoff: { should: false, reason: nil })

      # Act
      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert
      event = Autonomia::Agents::AgentEvent.replied.last
      expect(result.status).to eq(:replied)
      expect(event.message_id).to eq(result.message.id)
      expect(event.used_entry_ids).to eq([7])
      expect(event.model).to eq(Autonomia::Agents::Config::ANSWERER_MODEL)
      # Sem sinal de handoff: o espelho continua no comando e nada muda no ciclo.
      expect(conversation.reload.assignee_agent_bot_id).to eq(agent_bot.id)
      expect(Autonomia::Agents::AgentEvent.handed_off.count).to eq(0)
    end

    it 'posts the same reply, keeps the mirror bot and logs handed_off when the instruction signals handoff' do
      # Arrange
      stub_answer(handoff: { should: true, reason: 'human_requested' })

      # Act
      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert — a resposta ao cliente é a mesma; o espelho segue como ai_assignee até uma pessoa assumir (#1377).
      expect(result.status).to eq(:replied)
      expect(result.message.content).to eq('Entregamos em 2 dias.')
      expect(conversation.reload).to have_attributes(status: 'open', assignee_agent_bot_id: agent_bot.id, ai_assignee_type: 'AgentBot')
      expect(conversation.waiting_since).to be_present
      expect(Autonomia::Agents::AgentEvent.handed_off.last.handoff_reason).to eq('human_requested')
    end

    it 'does not hand off again when a concurrent caller handed off before the lock' do
      # Arrange — simula o 2º chamador: quem venceu o lock já passou a conversa (marca de espera de pessoa) por outra
      # conexão; este chamador só vê isso ao recarregar DENTRO do with_lock.
      stub_answer(handoff: { should: true, reason: 'human_requested' })
      allow(conversation).to receive(:with_lock).and_wrap_original do |original, &block|
        # rubocop:disable Rails/SkipsModelValidations -- escrita "por fora" (outra conexão) é o ponto do teste
        Conversation.where(id: conversation.id).update_all(additional_attributes: waiting_for_person)
        # rubocop:enable Rails/SkipsModelValidations
        original.call(&block)
      end

      # Act
      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert — a resposta ainda é postada (elegibilidade só olha assignee humano); handoff/evento NÃO duplicam.
      expect(result.status).to eq(:replied)
      expect(Autonomia::Agents::AgentEvent.handed_off.count).to eq(0)
    end

    it 'does not log handoff twice while the previous handoff still waits for a person' do
      # Arrange — passagem já feita, nenhuma pessoa entrou na conversa.
      conversation.update!(additional_attributes: waiting_for_person)
      stub_answer(handoff: { should: true, reason: 'human_requested' })

      # Act
      described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      # Assert
      expect(Autonomia::Agents::AgentEvent.handed_off.count).to eq(0)
    end

    it 'hands off again once a person took the conversation and gave it back' do
      # Arrange — 1ª passagem; uma pessoa entra e depois tira o nome dela.
      stub_answer(handoff: { should: true, reason: 'human_requested' })
      described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
      atendente = create(:user, account: account, role: :agent)
      create(:inbox_member, inbox: inbox, user: atendente)
      Conversations::AssignmentService.new(conversation: conversation, assignee_id: atendente.id).perform
      Conversations::AssignmentService.new(conversation: conversation, assignee_id: nil).perform

      # Act
      described_class.new(conversation: conversation.reload, agent_inbox: agent_inbox).perform

      # Assert
      expect(Autonomia::Agents::AgentEvent.handed_off.count).to eq(2)
    end
  end

  # #284 (Entrega 2a) — porta de engajamento ANTES da IA: público-alvo + horário de atuação.
  describe 'engagement gate' do
    let(:contact) { create(:contact, account: account, additional_attributes: { 'country_code' => 'BR' }) }
    let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: nil) }
    let(:brazil) { { 'attribute_key' => 'country_code', 'filter_operator' => 'equal_to', 'values' => ['BR'] } }
    let(:usa) { { 'attribute_key' => 'country_code', 'filter_operator' => 'equal_to', 'values' => ['US'] } }

    def stub_plain_answer
      answer = Autonomia::Agents::AnswerResult.new(reply: 'Olá!', confidence: 0.9, handoff: { should: false, reason: nil },
                                                   used_knowledge: [], answered_from_knowledge: false)
      allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: answer))
    end

    around do |example|
      with_modified_env AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false' do
        example.run
      end
    end

    before do
      conversation.update!(ai_assignee: agent_bot)
      create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'oi')
    end

    it 'behaves exactly as before when no audience or schedule is configured' do
      stub_plain_answer

      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(result.status).to eq(:replied)
      expect(conversation.reload.assignee_agent_bot_id).to eq(agent_bot.id)
      expect(Autonomia::Agents::AgentEvent.pluck(:event_type)).to eq(['replied'])
    end

    it 'replies normally when the contact is inside the audience' do
      agent.update!(config: { 'audience' => brazil })
      stub_plain_answer

      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(result.status).to eq(:replied)
      expect(Autonomia::Agents::AgentEvent.skipped_audience.count).to eq(0)
    end

    it 'never calls the LLM, keeps the mirror bot and logs skipped_audience when outside the audience' do
      agent.update!(config: { 'audience' => usa })
      expect(Autonomia::Agents::Answerer).not_to receive(:new)

      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(result.status).to eq(:skipped)
      expect(result.error).to eq('audience')
      expect(conversation.reload).to have_attributes(status: 'open', assignee_agent_bot_id: agent_bot.id)
      expect(conversation.messages.outgoing.count).to eq(0)
      event = Autonomia::Agents::AgentEvent.skipped_audience.last
      expect(event).to have_attributes(conversation_id: conversation.id, handoff_reason: 'audience')
    end

    it 'skips with skipped_schedule when outside the response window' do
      agent.update!(config: { 'response_window' => 'business_hours' })
      inbox.update!(working_hours_enabled: true)
      # still_eligible? recarrega a conversa (e a caixa) antes da porta: o stub precisa valer para
      # qualquer instância de Inbox.
      allow_any_instance_of(Inbox).to receive(:out_of_office?).and_return(true) # rubocop:disable RSpec/AnyInstance
      expect(Autonomia::Agents::Answerer).not_to receive(:new)

      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(result.status).to eq(:skipped)
      expect(conversation.reload.assignee_agent_bot_id).to eq(agent_bot.id)
      expect(Autonomia::Agents::AgentEvent.skipped_schedule.count).to eq(1)
    end

    it 'does not duplicate the handoff or the event when a concurrent caller handed off first' do
      agent.update!(config: { 'audience' => usa })
      allow(conversation).to receive(:with_lock).and_wrap_original do |original, &block|
        # rubocop:disable Rails/SkipsModelValidations -- escrita "por fora" (outra conexão) é o ponto do teste
        Conversation.where(id: conversation.id).update_all(additional_attributes: waiting_for_person)
        # rubocop:enable Rails/SkipsModelValidations
        original.call(&block)
      end

      result = described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(result.status).to eq(:skipped)
      expect(Autonomia::Agents::AgentEvent.count).to eq(0)
    end

    it 'does not log a second skip on later messages while the previous handoff still waits for a person' do
      agent.update!(config: { 'audience' => usa })
      described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform

      expect(Autonomia::Agents::AgentEvent.skipped_audience.count).to eq(1)
    end
  end

  # #3273 (T15): só o contratado com `rele_anexos` no catálogo relê os anexos de turnos anteriores.
  describe 'anexos anteriores da conversa' do
    let(:pdf) { Rails.root.join('spec/assets/sample.pdf') }

    around { |example| with_modified_env(AI_AGENT_MEDIA: 'true') { example.run } }

    def pdf_num_turno_anterior
      anterior = create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'segue a apólice')
      anexo = anterior.attachments.new(account_id: account.id, file_type: :file)
      anexo.file.attach(io: File.open(pdf), filename: 'apolice.pdf', content_type: 'application/pdf')
      anexo.save!
      create(:message, account: account, conversation: conversation, message_type: :outgoing, content: 'Recebi.')
    end

    def turno_depois_de_um_pdf(dono: agent)
      vinculo = Autonomia::Agents::AgentInbox.create!(agent: dono, inbox: inbox, account: account, agent_bot: agent_bot)
      pdf_num_turno_anterior
      abriu = create(:message, account: account, conversation: conversation, message_type: :incoming, content: 'cota aí')
      described_class.new(conversation: conversation, agent_inbox: vinculo, reply_to_message_id: abriu.id)
    end

    it 'agente sem rele_anexos não lê anexo anterior' do
      allow(Autonomia::Agents::Contratados::AnexosAnteriores).to receive(:completar).and_call_original

      media = turno_depois_de_um_pdf.send(:media)

      expect(media.documents).to be_empty
      expect(Autonomia::Agents::Contratados::AnexosAnteriores).not_to have_received(:completar)
    end

    it 'o contratado com rele_anexos lê o PDF do turno anterior, pelo delivery do turno' do
      justos = Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'sdr', status: :active, enabled: true,
                                                instruction: 'Atenda.', config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
      allow(Autonomia::Agents::Contratados::AnexosAnteriores).to receive(:completar).and_call_original
      responder = turno_depois_de_um_pdf(dono: justos)

      documento = responder.send(:media).documents.sole
      expect(documento[:name]).to eq('apolice.pdf')
      expect(documento[:text]).to be_present
      expect(documento[:enviado_em]).to be_present
      expect(Autonomia::Agents::Contratados::AnexosAnteriores).to have_received(:completar)
        .with(Autonomia::Agents::Operate::MessageMedia::EMPTY, agent: justos, delivery: responder.send(:delivery))
    end
  end
end
