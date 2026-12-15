require 'rails_helper'

RSpec.describe 'Notifications API', type: :request do
  let(:account) { create(:account) }

  describe 'GET /api/v1/accounts/{account.id}/notifications' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/notifications"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let!(:notification1) { create(:notification, account: account, user: admin) }
      let!(:notification2) { create(:notification, account: account, user: admin) }

      it 'returns all notifications' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: admin.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response.body).to include(notification1.notification_type)
        expect(response_json['data']['meta']['unread_count']).to eq 2
        expect(response_json['data']['meta']['count']).to eq 2
        # notification appear in descending order
        expect(response_json['data']['payload'].first['id']).to eq notification2.id
        expect(response_json['data']['payload'].first['primary_actor']).not_to be_nil
      end

      # #3508: o aviso da chave da OpenAI da conta tem o hook da integração como ator.
      it 'lists the account AI key notice with the integration as the actor' do
        allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
        hook = create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                                          settings: { 'api_key' => 'sk-da-conta' })
        create(:notification, account: account, user: admin, notification_type: :ia_da_conta, primary_actor: hook,
                              meta: { 'estado' => 'chave_invalida' })

        get "/api/v1/accounts/#{account.id}/notifications", headers: admin.create_new_auth_token, as: :json

        aviso = response.parsed_body['data']['payload'].first
        expect(aviso).to include('notification_type' => 'ia_da_conta', 'primary_actor' => { 'id' => hook.id, 'app_id' => 'crm_kanban_ai' })
        expect(aviso['push_message_body']).to include('OpenAI')
        expect(response.body).not_to include('sk-da-conta')
      end

      # #3931: o aviso do chat no ar tem o canal como ator; apagar o canal leva o aviso e a lista segue abrindo.
      it 'lists the website chat live notice, and keeps working after the channel is deleted' do
        web_widget = create(:channel_widget, account: account)
        inbox = web_widget.inbox
        create(:notification, account: account, user: admin, notification_type: :site_no_ar, primary_actor: web_widget,
                              meta: { 'site' => 'loja.com.br' })

        get "/api/v1/accounts/#{account.id}/notifications", headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body['data']['payload'].first).to include(
          'notification_type' => 'site_no_ar', 'primary_actor_type' => 'Channel::WebWidget',
          'primary_actor' => { 'id' => web_widget.id, 'inbox_id' => inbox.id },
          'push_message_title' => 'Your chat is live on loja.com.br',
          'push_message_body' => 'Your chat is live on loja.com.br: tap here and check who will answer.'
        )

        inbox.destroy!
        get "/api/v1/accounts/#{account.id}/notifications", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data']['payload'].pluck('id')).to eq([notification2.id, notification1.id])
      end
    end

    context 'when an agent can no longer access a conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:inbox) { create(:inbox, account: account) }
      let(:other_inbox) { create(:inbox, account: account) }
      let!(:notification) do
        create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account, inbox: inbox))
      end
      let!(:other_notification) do
        create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account, inbox: other_inbox))
      end

      before do
        create(:inbox_member, user: agent, inbox: inbox)
        create(:inbox_member, user: agent, inbox: other_inbox).destroy!
      end

      it 'keeps the notification in the list and counts' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: agent.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response_json['data']['payload'].pluck('id')).to contain_exactly(notification.id, other_notification.id)
        expect(response_json['data']['meta']['unread_count']).to eq 2
        expect(response_json['data']['meta']['count']).to eq 2
      end

      it 'returns conversation data only for the conversation the agent can access' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: agent.create_new_auth_token,
            as: :json

        payload = response.parsed_body['data']['payload'].index_by { |item| item['id'] }
        expect(payload[notification.id]['available']).to be(true)
        expect(payload[notification.id]['primary_actor']['id']).to eq(notification.primary_actor.display_id)
        expect(payload[notification.id]).to include('push_message_title', 'push_message_body', 'user', 'meta')

        expect(payload[other_notification.id]).to include(
          'available' => false,
          'primary_actor_type' => 'Conversation',
          'primary_actor_id' => other_notification.primary_actor_id
        )
        expect(payload[other_notification.id].keys).not_to include(
          'primary_actor', 'push_message_title', 'push_message_body', 'secondary_actor', 'user', 'meta'
        )
      end

      it 'includes the notification in the unread count' do
        get "/api/v1/accounts/#{account.id}/notifications/unread_count",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response.parsed_body).to eq 2
      end

      it 'does not update, snooze or mark the notification as unread' do
        other_notification.update!(read_at: 1.day.ago)
        original_read_at = other_notification.reload.read_at

        patch "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}",
              headers: agent.create_new_auth_token,
              as: :json
        expect(response).to have_http_status(:not_found)

        post "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}/snooze",
             headers: agent.create_new_auth_token,
             params: { snoozed_until: DateTime.now.utc + 1.day },
             as: :json
        expect(response).to have_http_status(:not_found)

        post "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}/unread",
             headers: agent.create_new_auth_token,
             as: :json
        expect(response).to have_http_status(:not_found)

        other_notification.reload
        expect(other_notification.read_at).to eq(original_read_at)
        expect(other_notification.snoozed_until).to be_nil
      end

      it 'deletes the notification' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Notification.exists?(other_notification.id)).to be(false)
      end

      it 'does not mark notifications as read for the conversation' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: agent.create_new_auth_token,
             params: { primary_actor_id: other_notification.primary_actor_id, primary_actor_type: 'Conversation' },
             as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification.reload.read_at).to be_nil
        expect(other_notification.reload.read_at).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/read_all' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification1) { create(:notification, account: account, user: admin) }
    let!(:notification2) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates all the notifications read at' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification1.reload.read_at).not_to eq('')
        expect(notification2.reload.read_at).not_to eq('')
      end

      it 'updates only the notifications read at for primary actor when param is passed' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             params: {
               primary_actor_id: notification1.primary_actor_id,
               primary_actor_type: notification1.primary_actor_type
             },
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification1.reload.read_at).not_to eq('')
        expect(notification2.reload.read_at).to be_nil
      end

      it 'does not mark notifications as read for a conversation from another account' do
        other_conversation = create(:conversation, account: create(:account))

        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             params: { primary_actor_id: other_conversation.id, primary_actor_type: 'Conversation' },
             as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification1.reload.read_at).to be_nil
        expect(notification2.reload.read_at).to be_nil
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/notifications/:id' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
            params: { read_at: true }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification read at' do
        patch "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
              headers: admin.create_new_auth_token,
              params: { read_at: true },
              as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.read_at).not_to eq('')
      end

      it 'does not update a notification reached via a different account that the user belongs to' do
        other_account = create(:account)
        create(:account_user, account: other_account, user: admin, role: :administrator)
        original_read_at = notification.read_at

        patch "/api/v1/accounts/#{other_account.id}/notifications/#{notification.id}",
              headers: admin.create_new_auth_token,
              params: { read_at: true },
              as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification.reload.read_at).to eq(original_read_at)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/notifications/unread_count' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/notifications/unread_count"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'returns notifications unread count' do
        2.times.each { create(:notification, account: account, user: admin) }
        get "/api/v1/accounts/#{account.id}/notifications/unread_count",
            headers: admin.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response_json).to eq 2
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/notifications/:id' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{notification.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'deletes the notification' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Notification.count).to eq(0)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/:id/snooze' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/snooze",
             params: { snoozed_until: DateTime.now.utc + 1.day }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification snoozed until' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/snooze",
             headers: admin.create_new_auth_token,
             params: { snoozed_until: DateTime.now.utc + 1.day },
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.snoozed_until).not_to eq('')
        expect(notification.reload.meta['last_snoozed_at']).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/:id/unread' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/unread"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification read at' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/unread",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.read_at).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/destroy_all' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:notification1) { create(:notification, account: account, user: admin) }
    let(:notification2) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/destroy_all"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'deletes all the read notifications' do
        expect(Notification::DeleteNotificationJob).to receive(:perform_later).with(admin, account, type: :read)

        post "/api/v1/accounts/#{account.id}/notifications/destroy_all",
             headers: admin.create_new_auth_token,
             params: { type: 'read' },
             as: :json

        expect(response).to have_http_status(:success)
      end

      it 'deletes all the notifications' do
        expect(Notification::DeleteNotificationJob).to receive(:perform_later).with(admin, account, type: :all)

        post "/api/v1/accounts/#{account.id}/notifications/destroy_all",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
      end
    end
  end
end
