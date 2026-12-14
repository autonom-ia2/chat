require 'rails_helper'

RSpec.describe Crm::Subjects::Naming do
  let(:account) { create(:account) }
  let(:codigo) { '5511900000001@c.us' }
  let(:contact) do
    create(:contact, account: account, name: 'Mari', phone_number: '+5511900000001', custom_attributes: { 'waha_whatsapp_chat_id' => codigo })
  end

  def card(title, contato: contact, metadata: {})
    Crm::Card.new(account: account, contact: contato, title: title, metadata: metadata)
  end

  # #3330: o card nasceu com o nome automático do contato, e o nome foi trocado pelo do WhatsApp depois.
  it 'o telefone formatado e o código do WhatsApp não são assunto, mesmo com o contato já com nome' do
    ['+55 11 90000-0001', '+5511900000001', codigo, 'Mari'].each do |titulo|
      expect(described_class.named?(card(titulo))).to be(false), titulo
    end
  end

  it 'assunto escrito continua assunto, inclusive o que começa com número' do
    ['Seguro do carro', '2 ingressos', '+55 11 90000-0002'].each do |titulo|
      expect(described_class.named?(card(titulo))).to be(true), titulo
    end
  end

  it 'assunto já marcado e card sem contato seguem como antes' do
    expect(described_class.named?(card('+55 11 90000-0001', metadata: { 'subject' => { 'source' => 'manual' } }))).to be(true)
    expect(described_class.named?(card('+55 11 90000-0001', contato: nil))).to be(true)
  end
end
