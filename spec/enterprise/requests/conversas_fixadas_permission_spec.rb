require 'rails_helper'

# #3363 com #1800: quem só lê conversas (conversation_view) também fixa, porque só arruma a própria lista. O resto da
# conversa continua fechado para escrita.
RSpec.describe 'Conversas fixadas por quem só lê', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:leitor) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}" }

  before do
    create(:inbox_member, user: leitor, inbox: inbox)
    funcao = create(:custom_role, account: account, permissions: ['conversation_view'])
    leitor.account_users.find_by(account: account).update!(custom_role: funcao)
  end

  it 'fixa, vê o que fixou e desafixa' do
    post "#{base}/conversations/#{conversation.display_id}/fixar", headers: leitor.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)

    get "#{base}/conversas_fixadas", headers: leitor.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to eq([conversation.display_id])

    delete "#{base}/conversations/#{conversation.display_id}/fixar", headers: leitor.create_new_auth_token, as: :json
    expect(ConversaFixada.count).to eq(0)
  end

  it 'continua sem escrever na conversa' do
    post "#{base}/conversations/#{conversation.display_id}/toggle_priority",
         params: { priority: 'high' }, headers: leitor.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
