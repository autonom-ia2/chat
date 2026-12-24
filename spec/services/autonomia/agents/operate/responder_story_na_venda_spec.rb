require 'rails_helper'

# #4011 com #4010: a pessoa marca a empresa num story, na caixa em que a venda está ligada. A marcação não é uma pergunta de preço: a
# dona só é avisada pela nota da marcação. O Answerer e a Venda::Resposta são os de verdade: só o cliente da IA é dublado.
RSpec.describe Autonomia::Agents::Operate::Responder do
  include_context 'with a venda na conversa'

  let(:link) { 'https://www.example.com/marcacao' }
  let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
  let(:config) { {} }
  let!(:atendente) { na_porta(agente('Ana', instruction: 'Receba bem.', config: { 'with_knowledge' => false }.merge(config))) }
  let(:vinculo) { Autonomia::Agents::AgentInbox.kept.find_by!(agent: atendente, inbox: inbox) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil, ai_assignee: vinculo.agent_bot) }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:pedidos) { [] }
  let(:resposta) { { reply: 'Obrigada por marcar a gente!', marcacao_no_story: 'elogio' } }

  around { |example| with_modified_env(AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'true') { example.run } }

  before do
    create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago)
    account.enable_features!('contato_relacao', 'agente_sabe_quem_fala')
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('www.example.com').and_return(['93.184.216.34'])
    stub_request(:get, link)
      .to_return(status: 200, body: Rails.root.join('spec/assets/avatar.png').binread, headers: { 'Content-Type' => 'image/png' })
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: { confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false, venda: {} }
        .merge(resposta).to_json }
    end
  end

  def marca
    create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming,
                     content: 'ana mencionou você no story: ', content_attributes: { image_type: 'story_mention' }).tap do |mensagem|
      mensagem.attachments.create!(account: account, file_type: :story_mention, external_url: link)
    end
  end

  def responder(mensagem)
    described_class.new(conversation: Conversation.find(conversation.id), agent_inbox: vinculo, reply_to_message_id: mensagem.id).perform
  end

  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing).pluck(:content)
  def notas = conversation.messages.reload.where(private: true).count
  def valor_de(mensagem) = mensagem.reload.content_attributes['marcacao_no_story']
  def espera? = conversation.reload.bot_handoff_waiting?

  it 'o elogio é agradecido, com os campos da venda e o da marcação no mesmo pedido', :aggregate_failures do
    mencao = marca
    responder(mencao)

    expect(pedidos.sole[:schema][:schema][:properties].keys).to include(:reply, :venda, :marcacao_no_story)
    expect(publicas).to eq(['Obrigada por marcar a gente!'])
    expect(valor_de(mencao)).to eq('elogio')
    expect(espera?).to be(false)
  end

  it 'a reclamação passa para a equipe, com a nota', :aggregate_failures do
    resposta.merge!(reply: 'Sinto muito. Passei para a equipe, que responde por aqui.', marcacao_no_story: 'reclamacao')
    responder(marca)

    expect(publicas).to eq(['Sinto muito. Passei para a equipe, que responde por aqui.'])
    expect(notas).to eq(1)
    expect(espera?).to be(true)
  end

  it 'a segunda do dia, que a IA deixou sem fala, não vira pergunta de preço', :aggregate_failures do
    responder(marca)
    resposta[:reply] = ''
    segunda = marca

    expect { responder(segunda) }.not_to have_enqueued_job(venda::SemRespostaJob)
    expect(valor_de(segunda)).to eq('elogio')
    expect(publicas.size).to eq(1)
    expect(espera?).to be(false)
  end

  it 'a IA falhou: a equipe recebe a nota da marcação, e não o aviso de preço', :aggregate_failures do
    allow(cliente).to receive(:create_with_tool_executor).and_raise(Crm::Ai::ResponsesClient::Error)
    mencao = marca

    expect { responder(mencao) }.not_to have_enqueued_job(venda::SemRespostaJob)
    expect(notas).to eq(1)
    expect(valor_de(mencao)).to be_nil
  end

  it 'a conferência de preço barrou a fala: marcar não vira interesse de compra', :aggregate_failures do
    resposta[:reply] = 'Obrigada! Hoje sai por R$ 77.'
    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error)

    expect { responder(marca) }.not_to have_enqueued_job(venda::AvisarJob)
    expect(Crm::MetaAdsCommentSale.count).to eq(0)
    expect(publicas).to be_empty
  end

  it 'marcou, escreveu, e a IA falhou: o aviso da venda sai', :aggregate_failures do
    allow(cliente).to receive(:create_with_tool_executor).and_raise(Crm::Ai::ResponsesClient::Error)
    marca
    pergunta = create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming, content: 'Quanto é?')

    expect { responder(pergunta) }.to have_enqueued_job(venda::SemRespostaJob).with(pergunta.id).once
  end
end
