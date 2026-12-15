require 'rails_helper'

RSpec.describe 'Callbacks API', type: :request do
  before do
    stub_request(:any, /graph.facebook.com/)
    # Mock new and return instance doubles defined above
    allow(Koala::Facebook::OAuth).to receive(:new).and_return(koala_oauth)
    allow(Koala::Facebook::API).to receive(:new).and_return(koala_api)

    allow(Facebook::Messenger::Subscriptions).to receive(:subscribe).and_return(true)
    allow(koala_api).to receive(:get_connections).with('me', 'accounts').and_return(
      [{ 'id' => facebook_page.page_id, 'access_token' => SecureRandom.hex(10), 'name' => 'Acme Support' }]
    )
    allow(koala_api).to receive(:get_connections).with(
      'me', '', { fields: 'name,instagram_business_account' }
    ).and_return(
      { 'name' => 'Acme Support', 'instagram_business_account' => { 'id' => 'instagram-business-id' } }
    )
    allow(koala_api).to receive(:get_object).with('me', { fields: 'id' }).and_return({ 'id' => valid_params[:page_id] })
    allow(koala_oauth).to receive(:exchange_access_token_info).and_return('access_token' => SecureRandom.hex(10))
  end

  let(:account) { create(:account) }
  let!(:facebook_page) { create(:channel_facebook_page, inbox: inbox, account: account) }
  let(:valid_params) { attributes_for(:channel_facebook_page).merge(inbox_name: 'Test Inbox') }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  # Doubles
  let(:koala_api) { instance_double(Koala::Facebook::API) }
  let(:koala_oauth) { instance_double(Koala::Facebook::OAuth) }

  describe 'POST /api/v1/accounts/{account.id}/callbacks/register_facebook_page' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized' do
        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: agent.create_new_auth_token,
               params: valid_params,
               as: :json
        end.not_to change(Channel::FacebookPage, :count)

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'registers a new facebook page with no avatar' do
        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
             headers: admin.create_new_auth_token,
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:success)

        channel = account.facebook_pages.find_by!(page_id: valid_params[:page_id])
        expect(channel.provider_name).to eq('Acme Support')
        expect(channel.instagram_id).to eq('instagram-business-id')
        expect(channel.inbox.name).to eq('Test Inbox')
        expect(koala_api).to have_received(:get_object).with('me', { fields: 'id' })
      end

      it 'registers a new facebook page with avatar' do
        buf = OpenURI::Buffer.new
        io = buf.io
        io.base_uri = URI.parse('https://example.org')
        allow_any_instance_of(URI::HTTP).to receive(:open).and_return(io) # rubocop:disable RSpec/AnyInstance

        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
             headers: admin.create_new_auth_token,
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:success)
      end

      it 'does not register the page when the page access token belongs to a different page' do
        allow(koala_api).to receive(:get_object).with('me', { fields: 'id' }).and_return({ 'id' => 'another-page-id' })

        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params,
               as: :json
        end.not_to change(Channel::FacebookPage, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(account.inboxes.find_by(name: 'Test Inbox')).to be_nil
      end

      it 'does not register the page when the page access token is invalid' do
        allow(koala_api).to receive(:get_object).with('me', { fields: 'id' })
                                                .and_raise(Koala::Facebook::AuthenticationError.new(400, 'Invalid OAuth access token'))

        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params,
               as: :json
        end.not_to change(Channel::FacebookPage, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(account.inboxes.find_by(name: 'Test Inbox')).to be_nil
      end

      it 'returns service unavailable without registering the page when Facebook is down' do
        allow(koala_api).to receive(:get_object).with('me', { fields: 'id' })
                                                .and_raise(Koala::Facebook::ServerError.new(503, 'Service Unavailable'))

        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params,
               as: :json
        end.not_to change(Channel::FacebookPage, :count)

        expect(response).to have_http_status(:service_unavailable)
        expect(account.inboxes.find_by(name: 'Test Inbox')).to be_nil
      end

      it 'keeps the same success response (#3911)' do
        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
             headers: admin.create_new_auth_token,
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:ok)
        created = account.inboxes.find_by!(name: 'Test Inbox')
        body = response.parsed_body
        expect(body.keys).to match_array(%w[id channel_id name channel_type avatar_url page_id enable_auto_assignment])
        expect(body.except('avatar_url')).to eq(
          'id' => created.id, 'channel_id' => created.channel_id, 'name' => 'Test Inbox', 'channel_type' => 'Channel::FacebookPage',
          'page_id' => valid_params[:page_id], 'enable_auto_assignment' => created.enable_auto_assignment
        )
      end

      it 'answers pagina_ja_conectada when the page already is a channel of this account (#3911)' do
        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params.merge(page_id: facebook_page.page_id),
               as: :json
        end.to not_change(Channel::FacebookPage, :count).and not_change(Inbox, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error_code' => 'pagina_ja_conectada')
      end

      # #2781: a mesma Página em outra conta não impede ligar nesta.
      it 'registers the page when it already is a channel of another account' do
        other_account = create(:account)
        create(:channel_facebook_page, page_id: valid_params[:page_id], account: other_account, inbox: create(:inbox, account: other_account))

        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
             headers: admin.create_new_auth_token,
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:ok)
        expect(account.facebook_pages.find_by(page_id: valid_params[:page_id])).to be_present
      end

      it 'answers nao_criou instead of a 500 when creating the channel fails, and still tracks the error (#3911)' do
        allow(koala_api).to receive(:get_object).with('me', { fields: 'id' }).and_raise(StandardError, 'falha ao criar')
        allow(ChatwootExceptionTracker).to receive(:new).and_call_original

        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params,
               as: :json
        end.to not_change(Channel::FacebookPage, :count).and not_change(Inbox, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error_code' => 'nao_criou')
        expect(ChatwootExceptionTracker).to have_received(:new).with(an_instance_of(StandardError))
      end

      it 'keeps the channel and the success response when only the page photo fails to enqueue (#3911)' do
        # A fila que falha ao receber o job da foto (depois do commit), sem mexer nos outros jobs.
        allow(ActiveJob::Base.queue_adapter).to receive(:enqueue).and_wrap_original do |original, job|
          raise StandardError, 'fila fora' if job.is_a?(Avatar::AvatarFromUrlJob)

          original.call(job)
        end

        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
               headers: admin.create_new_auth_token,
               params: valid_params,
               as: :json
        end.to change(Channel::FacebookPage, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['name']).to eq('Test Inbox')
        expect(ActiveJob::Base.queue_adapter).to have_received(:enqueue)
          .with(an_instance_of(Avatar::AvatarFromUrlJob))
      end

      it 'registers a new facebook page with avatar on redirect' do
        allow_any_instance_of(URI::HTTP).to receive(:open).and_raise(OpenURI::HTTPRedirect.new(nil, nil, URI.parse('https://example.org'))) # rubocop:disable RSpec/AnyInstance

        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page",
             headers: admin.create_new_auth_token,
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/callbacks/facebook_pages' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/callbacks/facebook_pages"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/callbacks/facebook_pages",
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'returns facebook pages of account' do
        post "/api/v1/accounts/#{account.id}/callbacks/facebook_pages",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.body).to include(facebook_page.page_id.to_s)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/callbacks/reauthorize_page' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/callbacks/reauthorize_page"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized' do
        expect do
          post "/api/v1/accounts/#{account.id}/callbacks/reauthorize_page",
               headers: agent.create_new_auth_token,
               params: { inbox_id: inbox.id },
               as: :json
        end.not_to(change { facebook_page.reload.page_access_token })

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'reauthorizes the page' do
        params = { inbox_id: inbox.id }
        inbox.update!(name: 'Custom Inbox Name')

        post "/api/v1/accounts/#{account.id}/callbacks/reauthorize_page",
             headers: admin.create_new_auth_token,
             params: params,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.body).to include(inbox.id.to_s)
        expect(facebook_page.reload.provider_name).to eq('Acme Support')
        expect(facebook_page.instagram_id).to eq('instagram-business-id')
        expect(inbox.reload.name).to eq('Custom Inbox Name')
      end

      it 'returns unprocessable_entity if no page found' do
        allow(koala_api).to receive(:get_connections).and_return([])
        params = { inbox_id: inbox.id }

        post "/api/v1/accounts/#{account.id}/callbacks/reauthorize_page",
             headers: admin.create_new_auth_token,
             params: params,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  # #2027: listing pages and registering one create a Facebook inbox, and reauthorizing swaps the page token: admin or
  # inbox_manage only, like any other inbox.
  describe 'agent without inbox_manage' do
    let(:agent) { create(:user, account: account, role: :agent) }

    it 'cannot list pages, register a page or reauthorize one', :aggregate_failures do
      token_antes = facebook_page.page_access_token

      expect do
        post "/api/v1/accounts/#{account.id}/callbacks/register_facebook_page", headers: agent.create_new_auth_token,
                                                                                params: valid_params, as: :json
      end.not_to change(Inbox, :count)
      expect(response).to have_http_status(:unauthorized)

      post "/api/v1/accounts/#{account.id}/callbacks/facebook_pages", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post "/api/v1/accounts/#{account.id}/callbacks/reauthorize_page", headers: agent.create_new_auth_token,
                                                                        params: { inbox_id: inbox.id }, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(facebook_page.reload.page_access_token).to eq(token_antes)
    end
  end
end
