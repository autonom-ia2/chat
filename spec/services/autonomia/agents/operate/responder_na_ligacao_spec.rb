require 'rails_helper'

# #3606 C4 — o cliente escreve no WhatsApp durante a ligação com a agente de voz: o agente de texto segura a resposta
# (a mensagem vai para a voz, e o turno de depois responde por escrito). Sem IA, sem custo. A ligação que só toca, a de
# uma pessoa da equipe e a que a ponte perdeu não seguram.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) { criar_principal(account, nome: 'Bia') }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:mensagem) { create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'oi') }
  let(:responder) { described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: mensagem.id) }

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before { lia_responde('Oi! Em que posso ajudar?') }

  def ligacao(status: 'in_progress', meta: { 'agente_ia' => agent.id }, **atributos)
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: "C#{SecureRandom.hex(3)}",
                  status: status, meta: meta, **atributos)
  end

  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing)

  it 'com a ligação da agente em curso e a ponte de pé, cala sem chamar a IA' do
    call = ligacao
    Waha::Ligacoes::Ia::SinalDeVida.renovar(call.id)

    resultado = responder.perform

    expect(resultado.status).to eq(:silenced)
    expect(Autonomia::Agents::Answerer).not_to have_received(:new)
    expect(publicas).to be_empty
  ensure
    Waha::Ligacoes::Ia::SinalDeVida.apagar(call.id) if call
  end

  it 'a ponte perdeu a ligação (sem sinal de vida): não segura, a IA responde' do
    ligacao

    expect(responder.perform.status).not_to eq(:silenced)
    expect(Autonomia::Agents::Answerer).to have_received(:new)
  end

  it 'a ligação que só toca não segura' do
    call = ligacao(status: 'ringing')
    Waha::Ligacoes::Ia::SinalDeVida.renovar(call.id)

    expect(responder.perform.status).not_to eq(:silenced)
    expect(Autonomia::Agents::Answerer).to have_received(:new)
  ensure
    Waha::Ligacoes::Ia::SinalDeVida.apagar(call.id) if call
  end

  it 'a ligação de uma pessoa da equipe não segura' do
    pessoa = create(:user, account: account, role: :agent)
    call = ligacao(meta: {}, accepted_by_agent: pessoa)
    Waha::Ligacoes::Ia::SinalDeVida.renovar(call.id)

    expect(responder.perform.status).not_to eq(:silenced)
    expect(Autonomia::Agents::Answerer).to have_received(:new)
  ensure
    Waha::Ligacoes::Ia::SinalDeVida.apagar(call.id) if call
  end
end
