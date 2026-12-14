require 'rails_helper'

describe CallFinder do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_twilio_sms, :with_voice, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  before do
    allow(Twilio::VoiceWebhookSetupService).to receive(:new)
      .and_return(instance_double(Twilio::VoiceWebhookSetupService, perform: "AP#{SecureRandom.hex(16)}"))
    create(:inbox_member, user: agent, inbox: inbox)
  end

  def perform(user, params = {})
    Current.account = account
    Current.account_user = account.account_users.find_by(user_id: user.id)
    described_class.new(user, account, params).perform
  end

  describe 'visibility' do
    let!(:agent_call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, accepted_by_agent: agent)
    end
    let!(:other_call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, accepted_by_agent: admin)
    end

    it 'lets an administrator see every call in the account' do
      result = perform(admin)
      expect(result[:count]).to eq(2)
      expect(result[:calls].map(&:id)).to contain_exactly(agent_call.id, other_call.id)
    end

    it 'lets an agent with report_manage see every call in the account' do
      report_manager = create(:user, account: account, role: :agent)
      custom_role = create(:custom_role, account: account, permissions: ['report_manage'])
      account.account_users.find_by(user_id: report_manager.id).update!(custom_role: custom_role)

      result = perform(report_manager)
      expect(result[:calls].map(&:id)).to contain_exactly(agent_call.id, other_call.id)
    end

    it 'limits a regular agent to calls they accepted in accessible conversations' do
      result = perform(agent)
      expect(result[:calls].map(&:id)).to contain_exactly(agent_call.id)
    end

    it 'limits a custom-role agent without report_manage to their own accepted calls' do
      scoped_agent = create(:user, account: account, role: :agent)
      custom_role = create(:custom_role, account: account, permissions: ['conversation_manage'])
      account.account_users.find_by(user_id: scoped_agent.id).update!(custom_role: custom_role)
      create(:inbox_member, user: scoped_agent, inbox: inbox)
      scoped_call = create(:call, account: account, inbox: inbox, conversation: conversation,
                                  contact: conversation.contact, accepted_by_agent: scoped_agent)

      result = perform(scoped_agent)
      expect(result[:calls].map(&:id)).to contain_exactly(scoped_call.id)
    end
  end

  # #3606 (P4): a ligação que a agente de IA atendeu não tem pessoa da equipe; quem vê a conversa vê a ligação.
  describe 'ligação que a agente de IA atendeu' do
    let!(:da_ia) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                    accepted_by_agent: nil, status: 'completed', meta: { Waha::Ligacoes::Ia::Atendimento::MARCA => 7 })
    end
    let!(:de_pessoa) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, accepted_by_agent: agent)
    end

    it 'aparece para o agente que vê a conversa, junto com as que ele atendeu, e a contagem bate com a lista' do
      result = perform(agent)
      expect(result[:calls].map(&:id)).to contain_exactly(da_ia.id, de_pessoa.id)
      expect(result[:count]).to eq(2)
    end

    it 'não aparece para o agente sem acesso à caixa da conversa' do
      sem_caixa = create(:user, account: account, role: :agent)

      expect(perform(sem_caixa)[:calls]).to be_empty
    end

    it 'a perdida, sem agente de IA nem pessoa, continua fora para o agente' do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                    accepted_by_agent: nil, status: 'no_answer')

      expect(perform(agent)[:calls].map(&:id)).to contain_exactly(da_ia.id, de_pessoa.id)
    end

    it 'o filtro agente_ia deixa só as da agente de IA' do
      expect(perform(admin, agente_ia: 'true')[:calls].map(&:id)).to contain_exactly(da_ia.id)
      expect(perform(agent, agente_ia: 'true')[:calls].map(&:id)).to contain_exactly(da_ia.id)
    end
  end

  describe 'ringing calls' do
    let(:other_agent) { create(:user, account: account, role: :agent) }
    let(:other_inbox) { create(:channel_twilio_sms, :with_voice, account: account).inbox }

    # The agents rung are recorded as the ring starts, as InboundCallBuilder does
    def ringing_call(conversation)
      call = create(:call, account: account, inbox: conversation.inbox, conversation: conversation, contact: conversation.contact,
                           status: 'ringing', accepted_by_agent: nil)
      call.update!(ring_state: { 'ring_recipient_ids' => Voice::VoipPushService.recipients_for(call).map(&:id) })
      call
    end

    it 'follows the agents the call rang, not a later reassignment' do
      call = ringing_call(conversation)
      conversation.update!(assignee: other_agent)

      expect(perform(agent, status: 'ringing')[:calls].map(&:id)).to contain_exactly(call.id)
      expect(perform(other_agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'hides a ringing call from an agent who dismissed it' do
      call = ringing_call(conversation)
      call.update!(ring_state: call.ring_state.merge('dismissed_user_ids' => [agent.id]))

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'shows an inbox member an unassigned call still ringing in their inbox' do
      call = ringing_call(conversation)

      result = perform(agent, status: 'ringing')
      expect(result[:calls].map(&:id)).to contain_exactly(call.id)
    end

    it 'hides an unassigned ringing call from a custom-role agent limited to their own conversations' do
      custom_role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
      account.account_users.find_by(user_id: agent.id).update!(custom_role: custom_role)
      ringing_call(conversation)

      result = perform(agent, status: 'ringing')
      expect(result[:calls]).to be_empty
    end

    it 'shows the assignee a ringing call in a conversation assigned to them' do
      conversation.update!(assignee: agent)
      call = ringing_call(conversation)

      expect(perform(agent, status: 'ringing')[:calls].map(&:id)).to contain_exactly(call.id)
    end

    it 'hides a ringing call whose conversation is assigned to someone else' do
      create(:inbox_member, user: other_agent, inbox: inbox)
      conversation.update!(assignee: other_agent)
      ringing_call(conversation)

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'hides a ringing call in an inbox the agent is not a member of' do
      ringing_call(create(:conversation, account: account, inbox: other_inbox))

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'shows an administrator only the ringing calls that ring them' do
      admin
      elsewhere = ringing_call(create(:conversation, account: account, inbox: other_inbox))
      mine = ringing_call(create(:conversation, account: account, inbox: inbox, assignee: admin))
      ringing_call(create(:conversation, account: account, inbox: inbox, assignee: agent))
      unassigned = ringing_call(conversation)

      expect(perform(admin, status: 'ringing')[:calls].map(&:id)).to contain_exactly(elsewhere.id, mine.id, unassigned.id)
    end

    it 'hides a ringing call from an agent who is not online' do
      ringing_call(conversation)
      account.account_users.find_by(user_id: agent.id).update!(availability: :busy)

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'hides a ringing call from an agent who turned calls off' do
      ringing_call(conversation)
      account.account_users.find_by(user_id: agent.id).update!(accepts_calls: false)

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'hides a ringing call another agent has already claimed' do
      call = ringing_call(conversation)
      call.update!(accepted_by_agent: other_agent)

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'hides an outbound call that is still ringing' do
      call = ringing_call(conversation)
      call.update!(direction: :outgoing)

      expect(perform(agent, status: 'ringing')[:calls]).to be_empty
    end

    it 'does not widen the history when ringing calls are not asked for' do
      ringing_call(conversation)

      expect(perform(agent)[:calls]).to be_empty
    end

    it 'keeps the agent\'s own accepted ringing calls alongside' do
      waiting = ringing_call(conversation)
      own = create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                          status: 'ringing', accepted_by_agent: agent)

      expect(perform(agent, status: 'ringing')[:calls].map(&:id)).to contain_exactly(own.id, waiting.id)
    end
  end

  describe 'filters' do
    let(:inbox2) { create(:inbox, account: account) }
    let(:conversation2) { create(:conversation, account: account, inbox: inbox2) }
    let(:agent2) { create(:user, account: account, role: :agent) }
    let!(:ringing) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                    status: 'ringing', direction: :incoming, accepted_by_agent: agent)
    end
    let!(:in_progress) do
      create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact,
                    status: 'in_progress', direction: :incoming, accepted_by_agent: agent)
    end
    let!(:completed) do
      create(:call, account: account, inbox: inbox2, conversation: conversation2, contact: conversation2.contact,
                    status: 'completed', direction: :outgoing, accepted_by_agent: agent2, created_at: 10.days.ago)
    end

    it 'filters by status using the display value' do
      expect(perform(admin, status: 'in-progress')[:calls].map(&:id)).to contain_exactly(in_progress.id)
    end

    it 'filters by direction using the display label' do
      expect(perform(admin, direction: 'outbound')[:calls].map(&:id)).to contain_exactly(completed.id)
    end

    it 'filters by inbox' do
      expect(perform(admin, inbox_id: inbox2.id)[:calls].map(&:id)).to contain_exactly(completed.id)
    end

    it 'filters by agent' do
      expect(perform(admin, agent_id: agent2.id)[:calls].map(&:id)).to contain_exactly(completed.id)
    end

    it 'filters by created_at date range' do
      params = { since: 2.days.ago.to_i.to_s, until: 1.hour.from_now.to_i.to_s }
      expect(perform(admin, params)[:calls].map(&:id)).to contain_exactly(ringing.id, in_progress.id)
    end
  end

  describe 'account scoping' do
    it 'never returns calls from another account' do
      other_account = create(:account)
      other_conversation = create(:conversation, account: other_account)
      create(:call, account: other_account, inbox: other_conversation.inbox, conversation: other_conversation,
                    contact: other_conversation.contact)

      expect(perform(admin)[:count]).to eq(0)
    end
  end

  # #3508: a gravação e o resumo da ligação WAHA na lista, sem uma consulta por linha.
  it 'carrega a gravação da linha na conversa e a chave da conta junto da lista' do
    linha = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :activity, content: 'Ligação')
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, message: linha)

    call = perform(admin)[:calls].first

    expect(call.association(:message)).to be_loaded
    expect(call.message.association(:attachments)).to be_loaded
    expect(call.association(:recording_attachment)).to be_loaded
    expect(call.account.association(:hooks)).to be_loaded
  end
end
