# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe AdministratorNotifications::ChannelNotificationsMailer do
  include_context 'with smtp config'

  let(:class_instance) { described_class.new }
  let!(:account) { create(:account) }
  let!(:administrator) { create(:user, :administrator, email: 'agent1@example.com', account: account) }
  let!(:another_administrator) { create(:user, :administrator, email: 'agent2@example.com', account: account) }

  describe 'facebook_disconnect' do
    before do
      stub_request(:post, /graph.facebook.com/)
    end

    let!(:facebook_channel) { create(:channel_facebook_page, account: account) }
    let!(:facebook_inbox) { create(:inbox, channel: facebook_channel, account: account) }

    context 'when sending the actual email' do
      let(:mail) { described_class.with(account: account).facebook_disconnect(facebook_inbox).deliver_now }

      it 'renders the subject' do
        expect(mail.subject).to eq('Your Facebook page connection has expired')
      end

      it 'renders the receiver email' do
        expect(mail.to).to contain_exactly(administrator.email, another_administrator.email)
      end
    end
  end

  describe 'whatsapp_disconnect' do
    let!(:whatsapp_channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let!(:whatsapp_inbox) { create(:inbox, channel: whatsapp_channel, account: account) }
    let(:mail) { described_class.with(account: account).whatsapp_disconnect(whatsapp_inbox).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq('Your Whatsapp connection has expired')
    end

    it 'renders the receiver email' do
      expect(mail.to).to contain_exactly(administrator.email, another_administrator.email)
    end
  end

  describe 'instagram_disconnect' do
    let!(:instagram_channel) { create(:channel_instagram, account: account) }
    let!(:instagram_inbox) { create(:inbox, channel: instagram_channel, account: account) }
    let(:mail) { described_class.with(account: account).instagram_disconnect(instagram_inbox).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq('Your Instagram connection has expired')
    end

    it 'renders the receiver email' do
      expect(mail.to).to contain_exactly(administrator.email, another_administrator.email)
    end
  end

  # #3326: um e-mail por pessoa. O que ela faz agora e o endereço do botão dependem de como ela reconecta.
  describe 'waha_disconnect' do
    let!(:conta) { create(:account, locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo') }
    let!(:carla) { create(:user, :administrator, account: conta, name: 'Carla') }
    let(:bruno) { create(:user, account: conta, role: :agent, name: 'Bruno') }
    let(:canal) do
      create(:channel_api, account: conta,
                           additional_attributes: { 'provider' => 'waha', 'session' => '5511900000001', 'app_id' => 'app_exemplo' })
    end
    let(:caixa) { canal.inbox.tap { |inbox| inbox.update!(name: 'Vendas <Centro>') } }
    let(:conexao) do
      Waha::Conexao.create!(account: conta, inbox: caixa, conectada_em: Time.zone.parse('2026-12-02 17:00 UTC'),
                            caiu_em: Time.zone.parse('2026-12-02 17:05 UTC'), confirmada_em: Time.zone.parse('2026-12-02 17:15 UTC'))
    end

    around { |example| with_modified_env('FRONTEND_URL' => 'https://painel.example', 'WAHA_RECONEXAO_DO_MEMBRO_CONTAS' => 'all') { example.run } }

    def email_para(pessoa)
      described_class.with(account: conta).waha_disconnect(conexao, pessoa).deliver_now
    end

    def texto(mail)
      mail.body.decoded.force_encoding('UTF-8')
    end

    it 'quem gerencia recebe desde quando, o efeito e o botão da aba de conexão' do
      mail = email_para(carla)
      corpo = texto(mail)

      expect([mail.subject, mail.to]).to eq(['O WhatsApp da caixa Vendas <Centro> desconectou', [carla.email]])
      expect(corpo).to include('Olá, Carla.', 'desde quarta-feira, 2 de dezembro, às 14h05.', 'Vendas &lt;Centro&gt;',
                               "https://painel.example/app/accounts/#{conta.id}/settings/inboxes/#{caixa.id}/connection")
      expect(corpo).not_to include('This email was sent by')
    end

    it 'o membro que pode reconectar vai à tela dele, e quem não pode sabe a quem pedir' do
      create(:inbox_member, user: bruno, inbox: caixa)
      expect(texto(email_para(bruno))).to include("/app/accounts/#{conta.id}/autonomia/invite-connection/#{caixa.id}")

      with_modified_env('WAHA_RECONEXAO_DO_MEMBRO_CONTAS' => nil) do
        expect(texto(email_para(bruno))).to include('Peça para Carla reconectar.', "/app/accounts/#{conta.id}/inbox/#{caixa.id}")
      end
    end

    it 'o lembrete diz que é o último' do
      conexao.update!(avisada_em: 1.day.ago, lembrada_em: Time.current)
      mail = email_para(carla)

      expect(mail.subject).to eq('O WhatsApp da caixa Vendas <Centro> continua desconectado')
      expect(texto(mail)).to include('Não vamos mandar outro e-mail sobre isso.')
    end

    it 'sai no idioma da conta' do
      conta.update!(locale: 'en')

      expect(email_para(carla).subject).to eq('The WhatsApp of the Vendas <Centro> inbox disconnected')
    end
  end
end
