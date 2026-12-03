require 'rails_helper'

# #3332 — em conversa de grupo do WhatsApp o agente de IA fica sempre calado: o turno do ReplyJob não chama o modelo e não
# posta nada. O mesmo turno, na mesma caixa, em conversa individual, responde. O grupo é reconhecido pelo identificador do
# canal, nunca pelo texto da mensagem.
RSpec.describe Autonomia::Agents::Operate::ReplyJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox.tap { |caixa| caixa.update!(enable_auto_assignment: false) } }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.', config: { 'with_knowledge' => false })
  end
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    allow(Rails.configuration.dispatcher).to receive(:dispatch)
    answer = Autonomia::Agents::AnswerResult.new(reply: 'Claro, te ajudo.', confidence: 0.9, handoff: { should: false, reason: nil },
                                                 used_knowledge: [], answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: answer))
    agent_inbox
  end

  def conversa_com(chat_id)
    contact = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: SecureRandom.uuid)
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox, assignee: nil)
    conversation.update!(ai_assignee: agent_bot)
    conversation
  end

  # O turno inteiro de uma mensagem: o gatilho e o settle (sem esperar a janela).
  def turno!(conversation, texto: 'oi')
    mensagem = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto)
    described_class.perform_now(conversation.id, mensagem.id, 'trigger')
    described_class.perform_now(conversation.id, mensagem.id, 'settle')
  end

  def postadas(conversation) = conversation.messages.reload.where(message_type: :outgoing)

  it 'no grupo, não chama o modelo e não posta nada, nem nota' do
    conversation = conversa_com('120363000000000000@g.us')

    turno!(conversation)

    expect(Autonomia::Agents::Answerer).not_to have_received(:new)
    expect(postadas(conversation)).to be_empty
    expect(conversation.reload.additional_attributes.to_h).not_to have_key(described_class::DEBOUNCE_KEY)
  end

  it 'na conversa individual da mesma caixa, responde, mesmo com um identificador de grupo escrito no texto' do
    conversation = conversa_com('5511999999999@c.us')

    turno!(conversation, texto: 'me coloca no grupo 120363000000000000@g.us')

    expect(postadas(conversation).pluck(:content)).to eq(['Claro, te ajudo.'])
  end

  # O contrato único por onde também passam os pedaços da resposta, o evento da cotação, a passagem e a entrega em segundo
  # plano.
  it 'no grupo, nenhum caminho do agente está autorizado; na conversa individual, todos' do
    grupo = conversa_com('120363000000000000@g.us')
    individual = conversa_com('5511999999999@c.us')
    operate = Autonomia::Agents::Operate

    expect([operate.authorized_agent_inbox(grupo), operate.eligible_agent_inbox(grupo), operate.vinculo_que_atenderia(grupo)]).to all(be_nil)
    expect(operate.no_comando?(grupo, agent_inbox)).to be(false)
    expect([operate.authorized_agent_inbox(individual), operate.eligible_agent_inbox(individual)]).to all(eq(agent_inbox))
    expect(operate.no_comando?(individual, agent_inbox)).to be(true)
  end
end
