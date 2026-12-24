require 'rails_helper'

# #4010: o turno da retomada, com o Responder de verdade. Só o motor da resposta é dublado.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::PedirONumero do
  include_context 'with a venda na conversa'

  let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 3.days.ago) }
  let(:atendente) { na_porta(agente('Ana', config: { 'with_knowledge' => false })) }
  let(:vinculo) { Autonomia::Agents::AgentInbox.kept.find_by!(agent: atendente, inbox: inbox) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil, ai_assignee: vinculo.agent_bot) } }
  let(:pedidos) { [] }

  around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run } }

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Quero!',
                     created_at: 22.5.hours.ago)
    conversation.update!(last_activity_at: 22.5.hours.ago)
    allow(venda::Resposta).to receive(:new) do |**pedido|
      pedidos << pedido
      instance_double(venda::Resposta, answer: resposta_da_lia('Oi! Ainda quer o curso?'), dados: {}, sem_resposta?: false)
    end
  end

  it 'o aviso é a pergunta do turno: pede o número só a quem não recusou, e quem recusou recebe uma pergunta', :aggregate_failures do
    sale = Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: 22.5.hours.ago)
    described_class.new(retomada: venda::Retomada.new(sale), agent_inbox: vinculo).perform

    expect(pedidos.sole[:query]).to eq(described_class::AVISO)
    expect(described_class::AVISO).to include('Se ela não recusou passar o número, pergunte em que WhatsApp', 'só nesse caso, pedir mais uma vez',
                                              'Se ela já disse que não quer passar o número, não peça', 'faça uma pergunta sobre isso')
    expect(conversation.messages.outgoing.last.content).to eq('Oi! Ainda quer o curso?')
    expect(conversation.reload.bot_handoff_waiting?).to be(false)
  end
end
