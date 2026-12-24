require 'rails_helper'

# #4010: o sino e o navegador da equipe.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Avisar do
  include_context 'with a venda na conversa'

  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }
  let(:conversation) { do_post(care).tap { |conversa| conversa.update!(assignee: nil) } }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Quero: hoje') }
  let(:sale) do
    Crm::MetaAdsCommentSale.create!(account: account, care: care, conversation: conversation, wants_at: Time.current, wants_message: message,
                                    phone: '+5511987654321')
  end

  around { |example| with_modified_env(VAPID_PUBLIC_KEY: 'teste') { example.run } }

  before do
    user
    conversation.contact.update!(name: 'Mari')
    allow(WebPush).to receive(:payload_send).and_return(true)
  end

  def navegador! = create(:notification_subscription, :browser_push, user: user, identifier: 'navegador')
  def avisos = Notification.venda_no_direct

  it 'cria o sino, toca no navegador e marca que avisou', :aggregate_failures do
    navegador!

    expect(described_class.interesse(sale, 'wants')).to eq(1)
    expect(sale.reload.alerted_at).to be_present
    expect(avisos.sole).to have_attributes(user_id: user.id, primary_actor: conversation, secondary_actor: message)
    expect(WebPush).to have_received(:payload_send) do |message:, **|
      expect(JSON.parse(message)).to include('title' => 'Mari quer comprar', 'body' => 'Quero: hoje')
      expect(message).not_to include('987654321')
    end
  end

  it 'a preferência antiga de push não impede' do
    navegador!
    user.notification_settings.find_by(account: account).update!(selected_push_flags: [])

    expect(described_class.interesse(sale, 'wants')).to eq(1)
  end

  it 'sem aparelho, recusado ou só no aplicativo: o sino fica, e não conta como avisado', :aggregate_failures do
    allow(WebPush).to receive(:payload_send).and_raise(StandardError)
    navegador!

    expect(described_class.interesse(sale, 'wants')).to eq(0)
    expect(sale.reload.alerted_at).to be_nil
    expect(avisos.count).to eq(1)
  end

  it 'o job refeito não repete o sino nem o toque', :aggregate_failures do
    navegador!
    2.times { described_class.interesse(sale, 'wants') }

    expect(avisos.count).to eq(1)
    expect(WebPush).to have_received(:payload_send).once
  end

  it 'quem desligou aquele aviso não recebe' do
    Crm::MetaAdsSaleAlert.create!(account: account, user: user, wants: false)
    described_class.interesse(sale, 'wants')

    expect(avisos).to be_empty
  end

  it 'o contato bloqueado não chama ninguém' do
    conversation.contact.update!(blocked: true)

    expect(described_class.interesse(sale.reload, 'wants')).to eq(0)
    expect(avisos).to be_empty
  end

  it 'sem produto certo: o sino diz que ela perguntou um preço, e nada entra na venda', :aggregate_failures do
    2.times { Crm::MetaAds::ComentariosIa::Venda::SemRespostaJob.perform_now(message.id) }

    expect(avisos.sole).to have_attributes(user_id: user.id, primary_actor: conversation, secondary_actor: message, meta: { 'caso' => 'price' })
    expect(Crm::MetaAdsCommentSale.count).to eq(0)
  end

  it 'o texto do sino: o título em destaque e a fala dela' do
    I18n.with_locale(:pt_BR) do
      aviso = Notification.new(account: account, user: user, notification_type: 'venda_no_direct', primary_actor: conversation,
                               secondary_actor: message, meta: { 'caso' => 'price' })

      expect(aviso.push_message_body).to eq('Mari perguntou um preço: Quero: hoje')
    end
  end

  it 'o Direct parou: avisa os administradores, menos quem fez', :aggregate_failures do
    outra = create(:user, account: account, role: :administrator)
    described_class.direct_parado(inbox, quem_fez: user.id)

    expect(Notification.direct_parado.sole).to have_attributes(user_id: outra.id, primary_actor: inbox.channel)
  end

  describe 'no WhatsApp' do
    let(:no_whatsapp) { instance_double(Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp, avisar: 1) }

    before { allow(Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp).to receive(:new).and_return(no_whatsapp) }

    it 'aceito só no WhatsApp também conta como avisado, e o job refeito não manda de novo', :aggregate_failures do
      2.times { described_class.interesse(sale, 'wants') }

      expect(sale.reload.alerted_at).to be_present
      expect(no_whatsapp).to have_received(:avisar).once.with(user)
      expect(Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp).to have_received(:new)
        .with(account, { 'caso' => 'wants', 'conversation_id' => conversation.id, 'message_id' => message.id }).twice
    end

    it 'o navegador de todas toca antes do primeiro WhatsApp' do
      create(:user, account: account, role: :administrator)
      ordem = []
      navegador = instance_double(Notification::PushNotificationService)
      allow(navegador).to receive(:perform) { ordem.push(:navegador).size }
      allow(Notification::PushNotificationService).to receive(:new).and_return(navegador)
      allow(no_whatsapp).to receive(:avisar) { ordem.push(:whatsapp).size }
      described_class.direct_parado(inbox)

      expect(ordem).to eq(%i[navegador navegador whatsapp whatsapp])
    end

    it 'a falha do navegador não apaga o aviso que o WhatsApp aceitou' do
      allow(Notification::PushNotificationService).to receive(:new).and_raise(StandardError)

      expect(described_class.interesse(sale, 'wants')).to eq(1)
    end

    it 'o Direct parado também vai, com a caixa' do
      described_class.direct_parado(inbox)

      expect(no_whatsapp).to have_received(:avisar).with(user)
      expect(Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp).to have_received(:new)
        .with(account, { 'caso' => 'direct_stopped', 'inbox_id' => inbox.id })
    end
  end
end
