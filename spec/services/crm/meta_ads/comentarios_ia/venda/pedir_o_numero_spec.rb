require 'rails_helper'

# #4010: o turno da retomada, com o Responder e a Venda::Resposta de verdade. Só o cliente da IA é dublado.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::PedirONumero do
  include_context 'with a venda na conversa'

  let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 3.days.ago) }
  let(:atendente) { na_porta(agente('Ana', config: config)) }
  let(:config) { { 'with_knowledge' => false } }
  let(:vinculo) { Autonomia::Agents::AgentInbox.kept.find_by!(agent: atendente, inbox: inbox) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil, ai_assignee: vinculo.agent_bot) } }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:pedidos) { [] }
  let(:fala) { 'Oi! Sobre o curso que você quer: em que WhatsApp, com DDD, e em que horário a equipe pode te chamar?' }

  around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run } }

  before do
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: { reply: fala, confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false,
                venda: {} }.to_json }
    end
    allow(cliente).to receive(:create).and_return({ text: { com_valores: fala, sem_valores: fala }.to_json })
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

  # O que o modelo leu num papel, em texto.
  def lido(papel) = pedidos.sole[:input].select { |item| item[:role] == papel }.map { |item| item[:content].to_json }
  def publicas = conversation.messages.reload.outgoing.where(private: false).pluck(:content)

  it 'o aviso vai como orientação do sistema, e no lugar da fala dela só fica que ela não escreveu', :aggregate_failures do
    retomar('Quero!')

    expect(lido('developer').join).to include('Se ela não recusou passar o número, pergunte em que WhatsApp, com DDD, e em que horário')
    expect(lido('user').join).to include('Quero!', described_class::SEM_FALA)
    expect(lido('user').join).not_to include('AVISO DO SISTEMA')
    expect(publicas).to include(fala)
    expect(conversation.reload.bot_handoff_waiting?).to be(false)
  end

  context 'when ela já disse que não quer passar o número' do
    let(:fala) { 'Oi! Você queria começar o curso. O que mais te atrapalha hoje?' }

    it 'a recusa chega ao modelo, com o aviso que manda não pedir e fazer uma pergunta', :aggregate_failures do
      retomar('Quero!', 'Não gosto de passar meu número')

      expect(lido('user').join).to include('Não gosto de passar meu número')
      expect(lido('developer').join).to include('Se ela já disse que não quer passar o número, não peça', 'faça uma pergunta sobre isso')
      expect(publicas).to include(fala)
    end
  end

  it 'nada fica gravado como fala dela' do
    retomar('Quero!')

    expect(conversation.messages.reload.incoming.pluck(:content)).to eq(['Quero!'])
  end

  context 'when o agente tem base' do
    let(:config) { {} }

    it 'a busca procura o que se vende ali, mesmo depois de uma mensagem apagada, e sem reescrever', :aggregate_failures do
      base = instance_double(Autonomia::Agents::Retriever, retrieve: [])
      allow(Autonomia::Agents::Retriever).to receive(:new).and_return(base)
      allow(Autonomia::Agents::RetrievalQuery).to receive(:reescrever)
      retomar('Quero!', I18n.t('conversations.messages.deleted'))

      expect(base).to have_received(:retrieve).with(['Curso'], anything)
      expect(Autonomia::Agents::RetrievalQuery).not_to have_received(:reescrever)
    end
  end

  ['R$ 10', 'golpe.example'].each do |dito|
    context "when o aviso tem #{dito}" do
      let(:fala) { "Aqui está: #{dito}" }

      it 'não vale como fonte: a fala não sai', :aggregate_failures do
        stub_const("#{described_class}::AVISO", "#{described_class::AVISO} #{dito}")
        retomar('Quero!')

        expect(lido('developer').join).to include(dito)
        expect(publicas).not_to include(fala)
      end
    end
  end
end
