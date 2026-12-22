require 'rails_helper'

describe Webhooks::InstagramEventsJob do
  subject(:instagram_webhook) { described_class }

  before do
    stub_request(:post, /graph\.facebook\.com/)
    stub_request(:get, 'https://www.example.com/test.jpeg')
      .to_return(status: 200, body: '', headers: {})
    stub_request(:get, 'https://lookaside.fbsbx.com/ig_messaging_cdn/?asset_id=17949487764033669&signature=test')
      .to_return(status: 200, body: '', headers: {})
    stub_request(:get, 'https://lookaside.fbsbx.com/ig_messaging_cdn/?asset_id=18091626484740369&signature=test')
      .to_return(status: 200, body: '', headers: {})
  end

  let!(:account) { create(:account) }

  def return_object_for(sender_id)
    { name: 'Jane',
      id: sender_id,
      account_id: instagram_messenger_inbox.account_id,
      profile_pic: 'https://chatwoot-assets.local/sample.png',
      username: 'some_user_name' }
  end

  describe '#perform' do
    context 'when handling messaging events for Instagram via Facebook page' do
      let!(:instagram_messenger_channel) { create(:channel_instagram_fb_page, account: account, instagram_id: 'chatwoot-app-user-id-1') }
      let!(:instagram_messenger_inbox) { create(:inbox, channel: instagram_messenger_channel, account: account, greeting_enabled: false) }
      let(:fb_object) { double }

      it 'creates incoming message in the instagram inbox' do
        dm_event = build(:instagram_message_create_event).with_indifferent_access
        sender_id = dm_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )
        instagram_webhook.perform_now(dm_event[:entry])

        expect(instagram_messenger_inbox.contacts.count).to be 1
        expect(instagram_messenger_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'some_user_name'
        expect(instagram_messenger_inbox.conversations.count).to be 1
        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.content_attributes['is_unsupported']).to be_nil
      end

      # #2113: a edição vale também para o Instagram ligado pela página do Facebook (o mesmo IGSID na caixa).
      it 'applies the customer edit (message_edit) to the existing message' do
        dm_event = build(:instagram_message_create_event, sender_id: 'Sender-id-edit-fb').with_indifferent_access
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(return_object_for('Sender-id-edit-fb').with_indifferent_access)
        instagram_webhook.perform_now(dm_event[:entry])
        edit_entry = [{
          id: 'ig-entry', time: 1_760_000_000,
          messaging: [{ sender: { id: 'Sender-id-edit-fb' }, recipient: { id: 'chatwoot-app-user-id-1' }, timestamp: 1_760_000_000_000,
                        message_edit: { mid: 'message-id-1', text: 'Edited by the customer', num_edit: 1 } }]
        }.with_indifferent_access]

        instagram_webhook.perform_now(edit_entry)

        message = instagram_messenger_inbox.messages.last
        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(message.content).to eq 'Edited by the customer'
        expect(message.content_attributes['edit_history'].last['content']).to eq 'This is the first message from the customer'
      end

      it 'creates standby message in the instagram inbox' do
        standby_event = build(:instagram_message_standby_event).with_indifferent_access
        sender_id = standby_event[:entry][0][:standby][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )
        instagram_webhook.perform_now(standby_event[:entry])

        expect(instagram_messenger_inbox.contacts.count).to be 1
        expect(instagram_messenger_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'some_user_name'
        expect(instagram_messenger_inbox.conversations.count).to be 1
        expect(instagram_messenger_inbox.messages.count).to be 1

        message = instagram_messenger_inbox.messages.last
        expect(message.content).to eq('This is the first standby message from the customer, after 24 hours.')
      end

      it 'handle instagram unsend message event' do
        unsend_event = build(:instagram_message_unsend_event).with_indifferent_access
        sender_id = unsend_event[:entry][0][:messaging][0][:sender][:id]

        message = create(:message, inbox_id: instagram_messenger_inbox.id, source_id: 'message-id-to-delete')
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          {
            name: 'Jane',
            id: sender_id,
            account_id: instagram_messenger_inbox.account_id,
            profile_pic: 'https://chatwoot-assets.local/sample.png'
          }.with_indifferent_access
        )
        message.attachments.new(file_type: :image, external_url: 'https://www.example.com/test.jpeg')

        expect(instagram_messenger_inbox.messages.count).to be 1

        instagram_webhook.perform_now(unsend_event[:entry])

        expect(instagram_messenger_inbox.messages.last.content).to eq 'This message was deleted'
        expect(instagram_messenger_inbox.messages.last.deleted).to be true
        expect(instagram_messenger_inbox.messages.last.attachments.count).to be 0
        expect(instagram_messenger_inbox.messages.last.reload.deleted).to be true
      end

      it 'creates incoming message with attachments in the instagram inbox' do
        attachment_event = build(:instagram_message_attachment_event).with_indifferent_access
        sender_id = attachment_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )
        instagram_webhook.perform_now(attachment_event[:entry])

        expect(instagram_messenger_inbox.contacts.count).to be 1
        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.attachments.count).to be 1
      end

      it 'creates incoming message with attachments in the instagram inbox for story mention' do
        story_mention_event = build(:instagram_story_mention_event).with_indifferent_access
        sender_id = story_mention_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access,
          { story:
            {
              mention: {
                link: 'https://www.example.com/test.jpeg',
                id: '17920786367196703'
              }
            },
            from: {
              username: 'Sender-id-1', id: 'Sender-id-1'
            },
            id: 'instagram-message-id-1234' }.with_indifferent_access
        )

        instagram_webhook.perform_now(story_mention_event[:entry])

        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.attachments.count).to be 1

        attachment = instagram_messenger_inbox.messages.last.attachments.last
        # Story media keeps the Meta URL, even with the downloaded copy (#2113): Meta forbids serving it.
        expect(attachment.file).to be_attached
        expect(attachment.push_event_data[:data_url]).to eq(attachment.external_url)
      end

      it 'creates incoming message with ig_story attachment in the instagram inbox' do
        ig_story_event = build(:instagram_ig_story_event).with_indifferent_access
        sender_id = ig_story_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )

        instagram_webhook.perform_now(ig_story_event[:entry])

        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.attachments.count).to be 1

        message = instagram_messenger_inbox.messages.last
        attachment = message.attachments.last

        expect(attachment.file_type).to eq 'ig_story'
        expect(attachment.external_url).to include 'lookaside.fbsbx.com'
        expect(message.content).to eq 'Shared story'
        expect(message.content_attributes['image_type']).to eq 'ig_story'
      end

      it 'creates incoming message with ig_post attachment in the instagram inbox' do
        ig_post_event = build(:instagram_ig_post_event).with_indifferent_access
        sender_id = ig_post_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )

        instagram_webhook.perform_now(ig_post_event[:entry])

        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.attachments.count).to be 1

        message = instagram_messenger_inbox.messages.last
        attachment = message.attachments.last

        expect(attachment.file_type).to eq 'ig_post'
        expect(attachment.external_url).to include 'ig_messaging_cdn'
        expect(message.content).to eq 'Shared post'
        expect(message.content_attributes['image_type']).to eq 'ig_post'
      end

      it 'does not create contact or messages when Facebook API call fails' do
        story_mention_echo_event = build(:instagram_story_mention_event_with_echo).with_indifferent_access

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_raise(Koala::Facebook::ClientError)

        instagram_webhook.perform_now(story_mention_echo_event[:entry])

        expect(instagram_messenger_inbox.contacts.count).to be 0
        expect(instagram_messenger_inbox.contact_inboxes.count).to be 0
        expect(instagram_messenger_inbox.messages.count).to be 0
      end

      it 'handle messaging_seen callback' do
        messaging_seen_event = build(:messaging_seen_event).with_indifferent_access

        expect(Instagram::ReadStatusService).to receive(:new).with(params: messaging_seen_event[:entry][0][:messaging][0],
                                                                   channel: instagram_messenger_inbox.channel).and_call_original
        instagram_webhook.perform_now(messaging_seen_event[:entry])
      end

      it 'handles unsupported message' do
        unsupported_event = build(:instagram_message_unsupported_event).with_indifferent_access
        sender_id = unsupported_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )

        instagram_webhook.perform_now(unsupported_event[:entry])
        expect(instagram_messenger_inbox.contacts.count).to be 1
        expect(instagram_messenger_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'some_user_name'
        expect(instagram_messenger_inbox.conversations.count).to be 1
        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.content_attributes['is_unsupported']).to be true
      end

      it 'handles instagram postback event and creates a message with the postback title' do
        postback_event = build(:instagram_postback_event).with_indifferent_access
        sender_id = postback_event[:entry][0][:messaging][0][:sender][:id]

        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          return_object_for(sender_id).with_indifferent_access
        )

        instagram_webhook.perform_now(postback_event[:entry])

        expect(instagram_messenger_inbox.contacts.count).to be 1
        expect(instagram_messenger_inbox.conversations.count).to be 1
        expect(instagram_messenger_inbox.messages.count).to be 1
        expect(instagram_messenger_inbox.messages.last.content).to eq 'Buy Now'
      end
    end

    context 'when handling messaging events for Instagram via Instagram login' do
      let!(:instagram_channel) { create(:channel_instagram, account: account, instagram_id: 'chatwoot-app-user-id-1') }
      let!(:instagram_inbox) { instagram_channel.inbox }

      before do
        instagram_channel.update(access_token: 'valid_instagram_token')

        stub_request(:get, %r{https://graph\.instagram\.com/v22\.0/Sender-id-.*\?.*})
          .to_return(
            status: 200,
            body: proc { |request|
              sender_id = request.uri.path.split('/').last.split('?').first
              {
                name: 'Jane',
                username: 'some_user_name',
                profile_pic: 'https://chatwoot-assets.local/sample.png',
                id: sender_id,
                follower_count: 100,
                is_user_follow_business: true,
                is_business_follow_user: true,
                is_verified_user: false
              }.to_json
            },
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'creates incoming message with correct contact info in the instagram direct inbox' do
        dm_event = build(:instagram_message_create_event).with_indifferent_access
        instagram_webhook.perform_now(dm_event[:entry])
        expect(instagram_inbox.contacts.count).to eq 1
        expect(instagram_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'some_user_name'
        expect(instagram_inbox.conversations.count).to eq 1
        expect(instagram_inbox.messages.count).to eq 1
        expect(instagram_inbox.messages.last.content_attributes['is_unsupported']).to be_nil
      end

      it 'sets correct instagram attributes on contact' do
        dm_event = build(:instagram_message_create_event).with_indifferent_access
        instagram_webhook.perform_now(dm_event[:entry])
        instagram_inbox.reload

        contact = instagram_inbox.contacts.last

        expect(contact.additional_attributes['social_instagram_follower_count']).to eq 100
        expect(contact.additional_attributes['social_instagram_is_user_follow_business']).to be true
        expect(contact.additional_attributes['social_instagram_is_business_follow_user']).to be true
        expect(contact.additional_attributes['social_instagram_is_verified_user']).to be false
      end

      # #4009: quem veio de comentário já tem contato, criado pelo privado, sem o perfil da Meta.
      context 'when the person already has a contact in the inbox' do
        let(:contact) { create(:contact, account: account, name: 'some_user_name') }
        let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: instagram_inbox, source_id: 'Sender-id-1') }
        let(:profile) { a_request(:get, %r{graph\.instagram\.com/v22\.0/Sender-id-1\?}) }

        after { Redis::Alfred.delete("instagram:perfil:#{contact_inbox.id}") }

        it 'reads the profile in a job, after the message is created', :aggregate_failures do
          dm_event = build(:instagram_message_create_event, sender_id: 'Sender-id-1').with_indifferent_access

          expect { instagram_webhook.perform_now(dm_event[:entry]) }
            .to have_enqueued_job(Instagram::PerfilDaPessoaJob).with(contact_inbox.id).exactly(:once)
          expect(instagram_inbox.messages.count).to eq 1
          expect(profile).not_to have_been_made

          perform_enqueued_jobs(only: Instagram::PerfilDaPessoaJob)
          expect(contact.reload.name).to eq 'Jane'
          expect(contact.additional_attributes).to include('social_instagram_follower_count' => 100,
                                                           'social_instagram_is_business_follow_user' => true)
        end

        it 'does not read the profile on an echo', :aggregate_failures do
          echo = build(:instagram_message_create_event, sender_id: 'Sender-id-1').with_indifferent_access
          messaging = echo[:entry][0][:messaging][0]
          messaging[:sender], messaging[:recipient] = messaging[:recipient], messaging[:sender]
          messaging[:message][:is_echo] = true

          expect { instagram_webhook.perform_now(echo[:entry]) }.not_to have_enqueued_job(Instagram::PerfilDaPessoaJob)
          expect(instagram_inbox.messages.outgoing.count).to eq 1
        end
      end

      it 'does not enqueue another profile read for a contact just created from it' do
        dm_event = build(:instagram_message_create_event).with_indifferent_access
        second = dm_event.deep_dup
        second[:entry][0][:messaging][0][:message][:mid] = 'message-id-2'

        expect { [dm_event, second].each { |event| instagram_webhook.perform_now(event[:entry]) } }
          .not_to have_enqueued_job(Instagram::PerfilDaPessoaJob)
        expect(instagram_inbox.messages.count).to eq 2
      end

      it 'handle instagram unsend message event' do
        unsend_event = build(:instagram_message_unsend_event).with_indifferent_access

        message = create(:message, inbox_id: instagram_inbox.id, source_id: 'message-id-to-delete', content: 'random_text')

        # Create attachment correctly with account association
        message.attachments.create!(
          file_type: :image,
          external_url: 'https://www.example.com/test.jpeg',
          account_id: instagram_inbox.account_id
        )

        expect(instagram_inbox.messages.count).to be 1

        instagram_webhook.perform_now(unsend_event[:entry])

        message.reload

        expect(message.content).to eq 'This message was deleted'
        expect(message.deleted).to be true
        expect(message.attachments.count).to be 0
      end

      # #2113: o cliente editou a mensagem no Instagram; o texto troca na mesma mensagem.
      it 'applies the customer edit (message_edit) to the existing message' do
        dm_event = build(:instagram_message_create_event, sender_id: 'Sender-id-edit').with_indifferent_access
        instagram_webhook.perform_now(dm_event[:entry])
        edit_entry = [{
          id: 'ig-entry', time: 1_760_000_000,
          messaging: [{ sender: { id: 'Sender-id-edit' }, recipient: { id: 'chatwoot-app-user-id-1' }, timestamp: 1_760_000_000_000,
                        message_edit: { mid: 'message-id-1', text: 'Edited by the customer', num_edit: 1 } }]
        }.with_indifferent_access]

        instagram_webhook.perform_now(edit_entry)

        message = instagram_inbox.messages.last
        expect(instagram_inbox.messages.count).to be 1
        expect(message.content).to eq 'Edited by the customer'
        expect(message.content_attributes['edit_history'].last['content']).to eq 'This is the first message from the customer'
      end

      it 'creates incoming message with attachments in the instagram direct inbox' do
        attachment_event = build(:instagram_message_attachment_event).with_indifferent_access
        instagram_webhook.perform_now(attachment_event[:entry])

        expect(instagram_inbox.contacts.count).to be 1
        expect(instagram_inbox.messages.count).to be 1
        expect(instagram_inbox.messages.last.attachments.count).to be 1
      end

      it 'handles unsupported message' do
        unsupported_event = build(:instagram_message_unsupported_event).with_indifferent_access
        instagram_webhook.perform_now(unsupported_event[:entry])
        expect(instagram_inbox.contacts.count).to be 1
        expect(instagram_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'some_user_name'
        expect(instagram_inbox.conversations.count).to be 1
        expect(instagram_inbox.messages.count).to be 1
        expect(instagram_inbox.messages.last.content_attributes['is_unsupported']).to be true
      end

      it 'creates incoming message with ig_story attachment in the instagram direct inbox' do
        ig_story_event = build(:instagram_ig_story_event).with_indifferent_access
        instagram_webhook.perform_now(ig_story_event[:entry])

        expect(instagram_inbox.messages.count).to be 1
        expect(instagram_inbox.messages.last.attachments.count).to be 1

        message = instagram_inbox.messages.last
        attachment = message.attachments.last

        expect(attachment.file_type).to eq 'ig_story'
        expect(attachment.external_url).to include 'lookaside.fbsbx.com'
        expect(message.content).to eq 'Shared story'
        expect(message.content_attributes['image_type']).to eq 'ig_story'
      end

      it 'creates incoming message with ig_post attachment in the instagram direct inbox' do
        ig_post_event = build(:instagram_ig_post_event).with_indifferent_access
        instagram_webhook.perform_now(ig_post_event[:entry])

        expect(instagram_inbox.messages.count).to be 1
        expect(instagram_inbox.messages.last.attachments.count).to be 1

        message = instagram_inbox.messages.last
        attachment = message.attachments.last

        expect(attachment.file_type).to eq 'ig_post'
        expect(attachment.external_url).to include 'ig_messaging_cdn'
        expect(message.content).to eq 'Shared post'
        expect(message.content_attributes['image_type']).to eq 'ig_post'
      end

      it 'does not create contact or messages when Instagram API call fails' do
        story_mention_echo_event = build(:instagram_story_mention_event_with_echo).with_indifferent_access

        stub_request(:get, %r{https://graph\.instagram\.com/v22\.0/.*\?.*})
          .to_return(status: 401, body: { error: { message: 'Invalid OAuth access token' } }.to_json)

        instagram_webhook.perform_now(story_mention_echo_event[:entry])

        expect(instagram_inbox.contacts.count).to be 0
        expect(instagram_inbox.contact_inboxes.count).to be 0
        expect(instagram_inbox.messages.count).to be 0
      end

      it 'handles messaging_seen callback' do
        messaging_seen_event = build(:messaging_seen_event).with_indifferent_access

        expect(Instagram::ReadStatusService).to receive(:new).with(params: messaging_seen_event[:entry][0][:messaging][0],
                                                                   channel: instagram_inbox.channel).and_call_original
        instagram_webhook.perform_now(messaging_seen_event[:entry])
      end

      it 'creates contact when Instagram API call returns `No matching Instagram user` (9010 error code)' do
        stub_request(:get, %r{https://graph\.instagram\.com/v22\.0/.*\?.*})
          .to_return(status: 401, body: { error: { message: 'No matching Instagram user', code: 9010 } }.to_json)

        dm_event = build(:instagram_message_create_event).with_indifferent_access
        sender_id = dm_event[:entry][0][:messaging][0][:sender][:id]
        instagram_webhook.perform_now(dm_event[:entry])

        expect(instagram_inbox.contacts.count).to be 1
        expect(instagram_inbox.contacts.last.name).to eq "Unknown (IG: #{sender_id})"
        expect(instagram_inbox.contacts.last.contact_inboxes.count).to be 1
        expect(instagram_inbox.contacts.last.contact_inboxes.first.source_id).to eq sender_id

        expect(instagram_inbox.conversations.count).to eq 1
        expect(instagram_inbox.messages.count).to eq 1
        expect(instagram_inbox.messages.last.content_attributes['is_unsupported']).to be_nil
      end

      # #2781: o mesmo Instagram ligado em duas contas recebe nas duas, como a Página no Messenger. Na conta que só tem a
      # Página com esse Instagram, a Página recebe; na conta com o login do Instagram, a Página da mesma conta não.
      context 'when the same Instagram is connected in other accounts' do
        let!(:other_channel) { create(:channel_instagram, account: create(:account), instagram_id: 'chatwoot-app-user-id-1') }
        let!(:same_account_page) { create(:channel_instagram_fb_page, account: account, instagram_id: 'chatwoot-app-user-id-1') }
        let!(:page_only) { create(:channel_instagram_fb_page, account: create(:account), instagram_id: 'chatwoot-app-user-id-1') }
        let!(:page_only_inbox) { create(:inbox, channel: page_only, account: page_only.account, greeting_enabled: false) }
        let!(:same_account_page_inbox) { create(:inbox, channel: same_account_page, account: account, greeting_enabled: false) }

        before do
          other_channel.update(access_token: 'valid_instagram_token')
          koala = double
          allow(Koala::Facebook::API).to receive(:new).and_return(koala)
          allow(koala).to receive(:get_object).and_return(
            { name: 'Jane', id: 'Sender-id-shared', account_id: page_only.account_id, username: 'some_user_name' }.with_indifferent_access
          )
        end

        it 'creates the incoming message once in each account' do
          dm_event = build(:instagram_message_create_event, sender_id: 'Sender-id-shared').with_indifferent_access
          instagram_webhook.perform_now(dm_event[:entry])

          expect([instagram_inbox, other_channel.inbox, page_only_inbox].map { |inbox| inbox.messages.count }).to eq([1, 1, 1])
          expect(same_account_page_inbox.messages.count).to eq 0
        end

        it 'keeps the echo of a reply sent by one account only in that account' do
          instagram_webhook.perform_now(build(:instagram_message_create_event, sender_id: 'Sender-id-shared').with_indifferent_access[:entry])
          conversation = instagram_inbox.conversations.sole
          create(:message, conversation: conversation, inbox: instagram_inbox, account: account, message_type: :outgoing,
                           source_id: 'mid-echo-1', content: 'Resposta da conta 1')
          echo = [{ id: 'chatwoot-app-user-id-1', time: 1_700_000_000,
                    messaging: [{ sender: { id: 'chatwoot-app-user-id-1' }, recipient: { id: 'Sender-id-shared' }, timestamp: 1_700_000_000_000,
                                  message: { mid: 'mid-echo-1', text: 'Resposta da conta 1', is_echo: true } }] }.with_indifferent_access]

          expect { instagram_webhook.perform_now(echo) }
            .not_to(change { [instagram_inbox, other_channel.inbox, page_only_inbox].map { |inbox| inbox.messages.count } })
        end

        it 'still delivers to the other accounts when one fails, and raises for the retry' do
          allow(Instagram::MessageText).to receive(:new).and_call_original
          allow(Instagram::MessageText).to receive(:new).with(anything, instagram_channel).and_raise(ActiveRecord::Deadlocked)
          dm_event = build(:instagram_message_create_event, sender_id: 'Sender-id-shared').with_indifferent_access

          expect { instagram_webhook.perform_now(dm_event[:entry]) }.to raise_error(ActiveRecord::Deadlocked)
          expect([other_channel.inbox, page_only_inbox].map { |inbox| inbox.messages.count }).to eq([1, 1])
        end

        it 'enqueues the referral only once, for every account' do
          entry = [{ id: 'chatwoot-app-user-id-1', time: 1_700_000_000,
                     messaging: [{ sender: { id: 'Sender-id-1' }, recipient: { id: 'chatwoot-app-user-id-1' }, timestamp: 1_700_000_000_000,
                                   referral: { source: 'ADS', ad_id: '120200000000000001', type: 'OPEN_THREAD' } }] }.with_indifferent_access]

          expect { instagram_webhook.perform_now(entry) }.to have_enqueued_job(Crm::MetaAds::MessagingReferralJob).exactly(:once)
        end
      end

      # #2406: a caixa do login único lê o perfil de quem mandou em graph.facebook.com, com o token da Página.
      it 'reads the sender profile on graph.facebook.com for a Facebook-login inbox' do
        instagram_channel.update!(login: 'facebook', page_id: '104000000000001')
        profile = stub_request(:get, %r{https://graph\.facebook\.com/v22\.0/Sender-id-fb\?.*})
                  .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                             body: { name: 'Jane', username: 'jane_fb', id: 'Sender-id-fb' }.to_json)

        instagram_webhook.perform_now(build(:instagram_message_create_event, sender_id: 'Sender-id-fb').with_indifferent_access[:entry])

        expect(profile).to have_been_requested
        expect(instagram_inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'jane_fb'
        expect(instagram_inbox.messages.count).to eq 1
      end

      it 'handles instagram postback event and creates a message with the postback title' do
        postback_event = build(:instagram_postback_event).with_indifferent_access

        instagram_webhook.perform_now(postback_event[:entry])

        expect(instagram_inbox.contacts.count).to be 1
        expect(instagram_inbox.conversations.count).to be 1
        expect(instagram_inbox.messages.count).to be 1
        expect(instagram_inbox.messages.last.content).to eq 'Buy Now'
      end

      # #4012: a pergunta pronta que a pessoa tocou chega como a mensagem dela, e não é chegada de campanha.
      it 'turns the tap on a ready question into a message with its text, with no campaign attached' do
        postback_event = build(:instagram_postback_event).with_indifferent_access
        postback_event[:entry][0][:messaging][0][:postback].merge!(title: 'Vocês entregam aqui?', payload: 'c2y-pergunta-1')

        instagram_webhook.perform_now(postback_event[:entry])

        expect(instagram_inbox.messages.sole).to have_attributes(content: 'Vocês entregam aqui?', message_type: 'incoming')
        expect(instagram_inbox.conversations.sole.additional_attributes).not_to include('referral')
      end

      # #4012: o link do Direct. O que cada porta faz está em spec/services/instagram/portas.
      context 'with our Direct link' do
        let(:porta) { create(:instagram_porta, :link, account: account, inbox: instagram_inbox) }
        let(:referral) { { ref: porta.codigo, source: 'IGME-SOURCE-LINK', type: 'OPEN_THREAD' } }

        before { account.enable_features!('instagram_portas_de_entrada') }

        it 'marks the first message or tap and welcomes the person, with no campaign attached', :aggregate_failures do
          { instagram_message_create_event: :message, instagram_postback_event: :postback }.each do |factory, field|
            event = build(factory).with_indifferent_access
            event[:entry][0][:messaging][0][field][:referral] = referral
            instagram_webhook.perform_now(event[:entry])

            conversation = instagram_inbox.conversations.order(:id).last
            expect(conversation.messages.incoming.sole.additional_attributes).to include('instagram_porta_id' => porta.id)
            expect(conversation.messages.template.sole.content).to eq(porta.mensagem)
            expect(conversation.additional_attributes).not_to include('referral', 'campaign_touches')
          end
        end

        it 'hands the click of someone who already had a chat to its job, and creates no message', :aggregate_failures do
          clicked_at = 1.minute.ago.to_i
          entry = [{ id: 'chatwoot-app-user-id-1', time: clicked_at,
                     messaging: [{ sender: { id: 'Sender-id-1' }, recipient: { id: 'chatwoot-app-user-id-1' }, timestamp: clicked_at * 1000,
                                   referral: referral }] }.with_indifferent_access]

          expect { instagram_webhook.perform_now(entry) }
            .to have_enqueued_job(Instagram::Portas::AbriuOLinkJob).with(porta.id, 'Sender-id-1', clicked_at).once
          expect(instagram_inbox.messages.count).to eq 0
        end
      end

      # #3306: o botão do privado de um comentário. O que o toque faz está no toque_spec.
      it 'hands the tap on our own private reply button to its job, without creating an incoming message' do
        account.enable_features!('meta_ads_comentarios_ia')
        care = create(:crm_meta_ads_comment_care, :so_quem_segue, account: account)
        path = Crm::MetaAdsCommentPath.create!(account: account, care: care, inbox: instagram_inbox, comment_id: 'c-1', person_id: 'Sender-id-1')
        postback_event = build(:instagram_postback_event, sender_id: 'Sender-id-1').with_indifferent_access
        postback_event[:entry][0][:messaging][0][:postback][:payload] = path.payload('opening_button')

        expect { instagram_webhook.perform_now(postback_event[:entry]) }
          .to have_enqueued_job(Crm::MetaAds::ComentariosIa::ToqueJob).with(path.id, 'opening_button', start_with('postback-'))
        expect(instagram_inbox.messages.count).to eq 0
      end
    end
  end
end
