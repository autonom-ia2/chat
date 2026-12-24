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
    allow(venda::Resposta).to receive(:new) do |**pedido|
      pedidos << pedido
      instance_double(venda::Resposta, answer: resposta_da_lia(fala), dados: {}, sem_resposta?: false)
    end
  end

  def retomar(*ela_disse)
    ela_disse.each do |texto|
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: texto,
                       created_at: 22.5.hours.ago)
    end
    conversation.update!(last_activity_at: 22.5.hours.ago)
    sale = Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: 22.5.hours.ago)
    described_class.new(retomada: venda::Retomada.new(sale), agent_inbox: vinculo).perform
  end

  def historico = pedidos.sole[:history].pluck(:content).join("\n")

  context 'when ela não recusou passar o número' do
    let(:fala) { 'Oi! Sobre o curso que você quer: em que WhatsApp, com DDD, e em que horário a equipe pode te chamar?' }

    it 'o modelo lê o que ela disse e o aviso, que manda perguntar o WhatsApp e o horário', :aggregate_failures do
      retomar('Quero!')

      expect(historico).to include('Quero!')
      expect(pedidos.sole[:query]).to include('Se ela não recusou passar o número, pergunte em que WhatsApp, com DDD, e em que horário',
                                              'só nesse caso, pedir mais uma vez é o certo')
      expect(conversation.messages.outgoing.last.content).to eq(fala)
      expect(conversation.reload.bot_handoff_waiting?).to be(false)
    end
  end

  context 'when ela já disse que não quer passar o número' do
    let(:fala) { 'Oi! Você queria começar o curso. O que mais te atrapalha hoje?' }

    it 'a recusa chega ao modelo, com o aviso que manda não pedir e fazer uma pergunta', :aggregate_failures do
      retomar('Quero!', 'Não gosto de passar meu número')

      expect(historico).to include('Não gosto de passar meu número')
      expect(pedidos.sole[:query]).to include('Se ela já disse que não quer passar o número, não peça', 'faça uma pergunta sobre isso')
      expect(conversation.messages.outgoing.last.content).to eq(fala)
    end
  end
end
