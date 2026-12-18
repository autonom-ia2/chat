require 'rails_helper'

# #3991 — o turno do lembrete de vencimento do seguro garantia: a fala do modelo leva a marca do evento, e a nova tentativa acha a
# fala e não fala de novo. A IA é dublada (`Answerer`); o turno, a entrega e a marca são os de verdade.
RSpec.describe Autonomia::Agents::Operate::ResponderAoEventoDaGarantia do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.')
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:emissao) do
    Autonomia::Agents::EmissaoDeGarantia.create!(account: account, conversation: conversation, chave_da_garantia: 'g-1', estado: 'emitida',
                                                 tentativa: 't', tentada_em: 30.days.ago, parcelas: 1, vence_em: Date.new(2027, 6, 20))
  end
  let(:evento) { Autonomia::Agents::Tools::EventoDaGarantia.new(emissao: emissao, garantia: 'do contrato 45/2026', data: '20/06/2027') }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    conversation.update!(ai_assignee: agent_inbox.agent_bot)
    answer = Autonomia::Agents::AnswerResult.new(reply: 'Oi! O seu seguro garantia do contrato 45/2026 vale até 20/06/2027. Mudou algo?',
                                                 confidence: 0.9, handoff: { should: false, reason: nil }, used_knowledge: [],
                                                 answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new).and_return(instance_double(Autonomia::Agents::Answerer, answer: answer))
  end

  def turno = described_class.new(conversation: conversation, agent_inbox: agent_inbox, evento: evento)

  it 'a fala leva a marca do evento, e a nova tentativa a acha sem falar de novo', :aggregate_failures do
    primeira = turno.perform

    expect(primeira.status).to eq(:replied)
    expect(primeira.message.content_attributes).to include(Autonomia::Agents::Tools::EventoDaGarantia::CHAVE => evento.marca)
    expect(evento.mensagem(conversation)).to eq(primeira.message)

    expect { expect(turno.perform.status).to eq(:replied) }.not_to change(conversation.messages, :count)
  end
end
