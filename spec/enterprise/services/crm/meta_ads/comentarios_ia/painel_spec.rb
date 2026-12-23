require 'rails_helper'

# #4059: com o Direct aberto, "Responder" leva à conversa só quem escreve nela. A função que só lê (conversation_view) vê a conversa ("Ver
# conversa") e responde no comentário.
RSpec.describe Crm::MetaAds::ComentariosIa::Painel do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:account_user) { agent.account_users.find_by(account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:linha) do
    { id: '1', network: 'instagram', author: 'ana', text: 'Quanto custa?', momento: 1.day.ago, inbox_id: inbox.id, post_id: '1790' }
  end
  let(:fonte) do
    instance_double(Crm::MetaAds::ComentariosIa::Fonte, ler: { status: 'ready', linhas: [linha], escondidas: [] },
                                                        redes: { 'instagram' => { inbox_id: inbox.id, post_id: '1790' } })
  end

  before do
    create(:inbox_member, user: agent, inbox: inbox)
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1790')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'oi', created_at: 2.hours.ago)
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '1', action: 'to_you', actor: 'ai',
                                      conversation: conversation)
  end

  # A mesma régua dos controllers (conversa_visivel?): ver a conversa.
  def item_com(*permissions)
    account_user.update!(custom_role: create(:custom_role, account: account, permissions: permissions))
    contexto = { user: agent, account: account, account_user: account_user.reload }
    described_class.new(account: account, alvo: { 'kind' => 'post', 'post_id' => '1790', 'networks' => ['instagram'] }, fonte: fonte,
                        conversation_access: ->(record) { Pundit.policy!(contexto, record).view? }, viewer: agent)
                   .payload[:to_see].sole
  end

  it 'quem só lê vê a conversa, e responde no comentário; quem escreve responde no Direct', :aggregate_failures do
    so_le = item_com('conversation_view')
    expect(so_le[:conversation_path]).to end_with("/conversations/#{conversation.display_id}")
    expect(so_le[:direct_open]).to be(false)

    expect(item_com('conversation_manage')).to include(direct_open: true)
  end
end
