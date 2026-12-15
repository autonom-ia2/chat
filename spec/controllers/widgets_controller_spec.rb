require 'rails_helper'

describe '/widget', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
  let(:payload) { { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id } }
  let(:token) { Widget::TokenService.new(payload: payload).generate_token }

  describe 'GET /widget' do
    it 'renders the page correctly when called with website_token' do
      url = widget_url(website_token: web_widget.website_token)

      expect { get url }.to change(Contact, :count).by(1).and change(ContactInbox, :count).by(1)

      expect(response).to be_successful
      expect(response.body).not_to include(token)
    end

    # #3687 e #3753 (A): o chat avisa o canal de onde carregou e se o código do site traz o botão escrito.
    it 'signals where the widget was seen and whether the site code has the bubble' do
      Redis::Alfred.scan_each(match: "WIDGET::VISTO_NO_SITE::#{web_widget.id}*") { |chave| Redis::Alfred.delete(chave) }
      url = widget_url(website_token: web_widget.website_token, cw_bubble: 'code')

      expect { get url, headers: { 'Referer' => 'https://loja.example.com/pagina?x=1' } }
        .to have_enqueued_job(Widget::VistoNoSiteJob).with(web_widget.id, 'https://loja.example.com', true, anything)
      expect(response).to be_successful
    end

    it 'takes the origin the SDK sends when the site sends no Referer' do
      Redis::Alfred.scan_each(match: "WIDGET::VISTO_NO_SITE::#{web_widget.id}*") { |chave| Redis::Alfred.delete(chave) }
      url = widget_url(website_token: web_widget.website_token, cw_bubble: 'channel', cw_origin: 'https://sem-referer.example.com')

      expect { get url }
        .to have_enqueued_job(Widget::VistoNoSiteJob).with(web_widget.id, 'https://sem-referer.example.com', false, anything)
    end

    it 'renders the page correctly when called with website_token and cw_conversation' do
      url = widget_url(website_token: web_widget.website_token, cw_conversation: token)

      expect { get url }.not_to(change { [Contact.count, ContactInbox.count] })

      expect(response).to be_successful
      expect(response.body).to include(token)
    end

    it 'creates a contact for a regular browser' do
      url = widget_url(website_token: web_widget.website_token)
      user_agent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'

      expect { get url, headers: { 'User-Agent' => user_agent } }.to change(Contact, :count).by(1).and change(ContactInbox, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('window.authToken')
    end

    it 'does not set the session cookie' do
      previous = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true

      get widget_url(website_token: web_widget.website_token)

      expect(response.headers['Set-Cookie'].to_s).not_to include('_chatwoot_session')
    ensure
      ActionController::Base.allow_forgery_protection = previous
    end

    it 'returns 404 when called with out website_token' do
      get widget_url
      expect(response).to have_http_status(:not_found)
    end

    it 'returns 401 if the account is suspended' do
      account.update!(status: :suspended)

      get widget_url(website_token: web_widget.website_token)
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to include('Account is suspended')
    end

    it 'returns 404 if the webwidget is deleted' do
      web_widget.delete

      get widget_url(website_token: web_widget.website_token)
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('web widget does not exist')
    end

    it 'renders only the portal fields the widget reads' do
      portal = create(:portal, account: account, custom_domain: 'help.example.com',
                               config: { allowed_locales: ['en'], draft_locales: ['fr'] })
      web_widget.inbox.update!(portal: portal)

      get widget_url(website_token: web_widget.website_token)

      expect(response).to be_successful
      expect(response.body).to include({ slug: portal.slug, config: { allowed_locales: ['en'] } }.to_json)
      expect(response.body).not_to include('help.example.com')
    end

    it 'renders a null portal when the inbox has none' do
      get widget_url(website_token: web_widget.website_token)

      expect(response.body).to include('portal: null,')
    end
  end
end
