require 'rails_helper'

# #4012: o Responder leva o anúncio que trouxe a pessoa no contexto do turno; sem a flag, o pedido fica o de antes.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { conta_da_fase2 }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) do
    clique = { 'source' => 'meta_ctd', 'source_id' => '238500000001', 'headline' => 'Sofá-cama Lisboa', 'touched_at' => 1.minute.ago.utc.iso8601 }
    create(:conversation, account: account, inbox: inbox, assignee: nil, additional_attributes: { 'campaign_touches' => [clique] })
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: criar_principal(account), inbox: inbox, account: account,
                                          agent_bot: create(:agent_bot, account: account))
  end
  let(:pedidos) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    resultado = Autonomia::Agents::AnswerResult.new(reply: 'Certo.', confidence: 0.9, handoff: { should: false, reason: nil })
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**kwargs|
      pedidos << kwargs
      instance_double(Autonomia::Agents::Answerer, answer: resultado)
    end
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Posso saber mais sobre isso?')
  end

  it 'com a flag, o anúncio vai no contexto do turno, e nunca na fala da pessoa' do
    account.enable_features!('agente_sabe_de_onde_veio')
    described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
    expect(pedidos.last[:contexto_do_turno]).to include('"titulo":"Sofá-cama Lisboa"')
    expect(pedidos.last[:query]).to eq('Posso saber mais sobre isso?')
  end

  it 'com quem é próximo do dono, só a regra de não oferecer: o anúncio não vai' do
    account.enable_features!('agente_sabe_de_onde_veio', 'contato_relacao', 'agente_sabe_quem_fala')
    conversation.contact.update!(relacao: :proxima, relacao_marcada_em: 1.day.ago)
    assunto = instance_double(Autonomia::Agents::Operate::AssuntoComPessoaProxima, da_empresa?: true)
    allow(Autonomia::Agents::Operate::AssuntoComPessoaProxima).to receive(:new).and_return(assunto)
    described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
    expect(pedidos.last[:contexto_do_turno]).to eq(Autonomia::Agents::QuemFala::PROXIMA)
  end

  it 'com quem já é cliente, a regra de não oferecer de novo vem depois do anúncio' do
    account.enable_features!('agente_sabe_de_onde_veio')
    allow(Autonomia::Agents::QuemFala).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::QuemFala, proxima?: false, regra: 'Quem escreve já é cliente.', link_do_aviso: nil))
    described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
    expect(pedidos.last[:contexto_do_turno]).to include('Sofá-cama Lisboa').and(end_with("\n\nQuem escreve já é cliente."))
  end

  it 'sem a flag, o Answerer nem recebe o argumento' do
    described_class.new(conversation: conversation, agent_inbox: agent_inbox).perform
    expect(pedidos.last).not_to have_key(:contexto_do_turno)
  end
end
