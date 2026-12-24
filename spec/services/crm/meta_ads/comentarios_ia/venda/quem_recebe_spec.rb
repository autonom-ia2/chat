require 'rails_helper'

# #4010: quem da equipe recebe um aviso da venda, e se ele pode tocar.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::QuemRecebe do
  include_context 'with a venda na conversa'

  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:quem) { described_class.new(account: account, conversation: conversation) }

  before { user.update!(display_name: 'Carla Souza') }

  it 'sem ninguém na conversa, quem administra a conta; com alguém, só ela', :aggregate_failures do
    atendente = create(:user, account: account, role: :agent, name: 'Beto Lima')
    expect(quem.pessoas('wants')).to eq([user])
    expect(quem.nome('wants')).to eq('Carla')

    create(:inbox_member, user: atendente, inbox: inbox)
    conversation.update!(assignee: atendente)
    expect(described_class.new(account: account, conversation: conversation).pessoas('wants')).to eq([atendente])
  end

  it 'quem desligou aquele aviso fica fora só dele', :aggregate_failures do
    Crm::MetaAdsSaleAlert.create!(account: account, user: user, price: false)

    expect(quem.pessoas('price')).to eq([])
    expect(quem.pessoas('wants')).to eq([user])
  end

  it 'quem está com a conversa mas não a vê mais não recebe' do
    atendente = create(:user, account: account, role: :agent)
    conversation.update!(assignee: atendente)
    allow(ConversationPolicy).to receive(:new).and_return(instance_double(ConversationPolicy, show?: false))

    expect(quem.pessoas('wants')).to eq([])
  end

  it 'só toca em quem tem o navegador inscrito: sem inscrição ou só com o aplicativo, não', :aggregate_failures do
    expect(quem.alcanca?('wants')).to be(false)
    create(:notification_subscription, :fcm, user: user, identifier: 'app')
    expect(quem.alcanca?('wants')).to be(false)

    create(:notification_subscription, :browser_push, user: user, identifier: 'navegador')
    expect(quem.alcanca?('wants')).to be(true)
  end

  it 'com mais de uma pessoa, o nome não é de ninguém' do
    create(:user, account: account, role: :administrator)

    expect(quem.nome('wants')).to be_nil
  end

  # O número que pode mandar é conferido no Crm::AvisoNoWhatsapp::Numeros.
  it 'sem navegador, o WhatsApp que ela deixou também alcança; só o dela, e só o aviso ligado', :aggregate_failures do
    numeros = instance_double(Crm::AvisoNoWhatsapp::Numeros, alcanca?: true)
    allow(Crm::AvisoNoWhatsapp::Numeros).to receive(:new).and_return(numeros)
    Crm::MetaAdsSaleAlert.create!(account: account, user: create(:user, account: account, role: :agent), phone: '+5521977776666')
    expect(quem.alcanca?('wants')).to be(false)

    Crm::MetaAdsSaleAlert.create!(account: account, user: user, phone: '+5511987654321', price: false)
    expect(quem.alcanca?('wants')).to be(true)
    expect(quem.alcanca?('price')).to be(false)
    expect(numeros).to have_received(:alcanca?).with('+5511987654321')
  end
end
