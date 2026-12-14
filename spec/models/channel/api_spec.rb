# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Channel::Api do
  # This validation happens in ApplicationRecord
  describe 'WAHA cleanup' do
    let(:client) { instance_double(Waha::Client, delete_app: true, delete_session: true) }
    let(:channel_api) do
      create(
        :channel_api,
        additional_attributes: {
          'provider' => 'waha',
          'session' => '5511999999999',
          'app_id' => 'app_chatwoot',
          'phone_numbers_app_id' => 'br_numbers'
        }
      )
    end

    let(:apps) do
      [conector('app_chatwoot', channel_api),
       { 'id' => 'br_numbers', 'session' => '5511999999999', 'app' => 'brazilian-phone-numbers' }]
    end

    before do
      allow(Waha::Client).to receive(:new).and_return(client)
      allow(client).to receive(:list_apps).with('5511999999999') { apps }
    end

    def conector(id, canal)
      { 'id' => id, 'session' => '5511999999999', 'app' => 'chatwoot', 'enabled' => true,
        'config' => { 'url' => 'https://painel.example', 'accountId' => canal.account_id, 'inboxIdentifier' => canal.identifier } }
    end

    it 'removes both managed apps and the session when the channel is deleted' do
      channel_api.destroy!

      expect(client).to have_received(:delete_app).with('app_chatwoot').once
      expect(client).to have_received(:delete_app).with('br_numbers').once
      expect(client).to have_received(:delete_session).with('5511999999999').once
    end

    it 'keeps the session when another inbox still uses it (#2478)' do
      irma = create(:channel_api, additional_attributes: { 'provider' => 'waha', 'session' => '5511999999999', 'app_id' => 'outro' })
      apps << conector('outro', irma)

      channel_api.destroy!

      expect(client).to have_received(:delete_app).with('app_chatwoot').once
      expect(client).not_to have_received(:delete_session)
    end

    it 'finds what is of the inbox when the channel goes with it (#3349)' do
      channel_api.inbox.destroy!

      expect(client).to have_received(:delete_app).with('app_chatwoot').once
      expect(client).to have_received(:delete_session).with('5511999999999').once
    end

    it 'removes nothing from the engine when the configuration does not match (#3349)' do
      alheio = create(:channel_api)
      apps.replace([conector('app_chatwoot', alheio), { 'id' => 'br_numbers', 'session' => '5511999999999', 'app' => 'brazilian-phone-numbers' }])
      proxy_da(alheio.account_id)

      channel_api.destroy!

      expect(client).not_to have_received(:delete_app)
      expect(client).not_to have_received(:delete_session)
      expect(WhatsappProxy::Assignment.count).to eq(1)
    end

    it 'does not remove the recorded app when it is of another session (#3349)' do
      apps.first['id'] = 'app_novo'

      channel_api.destroy!

      expect(client).to have_received(:delete_app).with('app_novo').once
      expect(client).not_to have_received(:delete_app).with('app_chatwoot')
      expect(client).to have_received(:delete_session).once
    end

    it 'still removes the session when the connector is already gone (#3349)' do
      apps.clear

      channel_api.destroy!

      expect(client).to have_received(:delete_session).with('5511999999999').once
    end

    it 'removes nothing from the engine when it does not answer, the inbox goes anyway, and the cleanup waits for it (#3349, #3407)' do
      allow(client).to receive(:list_apps).and_raise(Waha::Client::Error, 'boom')
      proxy_da(channel_api.account_id)
      atributos = channel_api.additional_attributes

      expect { channel_api.destroy! }.to have_enqueued_job(Waha::LimparCaixaApagadaJob)
        .with(channel_api.account_id, channel_api.identifier, atributos)

      expect(described_class.exists?(channel_api.id)).to be(false)
      expect(client).not_to have_received(:delete_session)
      # O IP fica com o número até a sessão sair do motor.
      expect(WhatsappProxy::Assignment.count).to eq(1)
    end

    it 'still lets the inbox go when the cleanup fails for another reason' do
      allow(client).to receive(:list_apps).and_raise(ArgumentError)

      expect { channel_api.destroy! }.not_to have_enqueued_job(Waha::LimparCaixaApagadaJob)
      expect(described_class.exists?(channel_api.id)).to be(false)
    end

    it 'leaves the engine alone when the caller undoes the remote side itself (#2478)' do
      channel_api.skip_waha_remote_cleanup = true

      channel_api.destroy!

      expect(client).not_to have_received(:delete_app)
      expect(client).not_to have_received(:delete_session)
    end

    it 'leaves the engine alone when the flagged channel goes with its inbox (#2478)' do
      inbox = channel_api.inbox
      inbox.channel.skip_waha_remote_cleanup = true

      inbox.destroy!

      expect(described_class.exists?(channel_api.id)).to be(false)
      expect(client).not_to have_received(:delete_session)
    end

    it 'takes the number off its Webshare IP (#1516)' do
      proxy_da(channel_api.account_id)

      channel_api.destroy!

      expect(WhatsappProxy::Assignment.count).to eq(0)
    end

    def proxy_da(account_id)
      WhatsappProxy::Assignment.create!(session_name: '5511999999999', account_id: account_id, pool: 'datacenter',
                                        webshare_proxy_id: '1', proxy_address: '10.0.0.1', proxy_port: 6000,
                                        assigned_at: Time.current)
    end
  end

  describe 'length validations' do
    let(:channel_api) { create(:channel_api) }

    context 'when it validates webhook_url length' do
      it 'valid when within limit' do
        channel_api.webhook_url = 'a' * Limits::URL_LENGTH_LIMIT
        expect(channel_api.valid?).to be true
      end

      it 'invalid when crossed the limit' do
        channel_api.webhook_url = 'a' * (Limits::URL_LENGTH_LIMIT + 1)
        channel_api.valid?
        expect(channel_api.errors[:webhook_url]).to include("is too long (maximum is #{Limits::URL_LENGTH_LIMIT} characters)")
      end
    end
  end
end
