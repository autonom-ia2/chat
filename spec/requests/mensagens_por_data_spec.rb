require 'rails_helper'

# #3352: só a lista de mensagens da conta aceita `by_date`. O site e a API pública continuam na busca por número.
RSpec.describe 'Mensagens por data', type: :request do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, email: nil) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let!(:resposta) { gravar(1.hour.ago) }
  let!(:campanha) { gravar(2.hours.ago) }

  def gravar(data)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, created_at: data,
                     content_attributes: { history_import: true })
  end

  def ids(mensagens)
    mensagens.pluck('id')
  end

  context 'with the account messages API' do
    let(:inbox) { create(:inbox, account: account) }
    let(:agent) { create(:user, account: account, role: :agent) }
    let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages" }

    before { create(:inbox_member, inbox: inbox, user: agent) }

    it 'pagina pela data quando o painel pede' do
      get url, params: { before: resposta.id, by_date: true }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:success)
      expect(ids(response.parsed_body['payload'])).to eq([campanha.id])
    end

    it 'pagina pelo número quando o pedido traz só o número' do
      get url, params: { before: resposta.id }, headers: agent.create_new_auth_token

      expect(response.parsed_body['payload']).to eq([])
    end
  end

  context 'with the website widget' do
    let(:widget) { create(:channel_widget, account: account) }
    let(:inbox) { widget.inbox }
    let(:token) { Widget::TokenService.new(payload: { source_id: contact_inbox.source_id, inbox_id: inbox.id }).generate_token }

    it 'ignora o pedido por data' do
      get '/api/v1/widget/messages', params: { website_token: widget.website_token, before: resposta.id, by_date: true },
                                     headers: { 'X-Auth-Token' => token }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['payload']).to eq([])
    end
  end

  context 'with the public API' do
    let(:channel) { create(:channel_api, account: account) }
    let(:inbox) { channel.inbox }

    it 'ignora o pedido por data' do
      get "/public/api/v1/inboxes/#{channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages",
          params: { before: resposta.id, by_date: true }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body).to eq([])
    end
  end
end
