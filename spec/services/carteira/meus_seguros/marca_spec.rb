require 'rails_helper'

# O WhatsApp da corretora na página "Meus seguros" (#4145). Os números são fictícios.
RSpec.describe Carteira::MeusSeguros::Marca do
  let(:account) { conta_com_carteira }

  it 'fala com o número da caixa por onde o link saiu, também na Twilio, e o SMS não conta', :aggregate_failures do
    create(:channel_twilio_sms, :with_phone_number, account: account)
    expect(described_class.whatsapp(account)).to be_nil

    twilio = create(:channel_twilio_sms, :whatsapp, account: account, messaging_service_sid: nil, phone_number: '+5511900000061').inbox
    oficial = caixa_oficial(account)
    expect(described_class.whatsapp(account, twilio)).to eq('5511900000061')
    expect(described_class.whatsapp(account, oficial)).to eq(oficial.channel.phone_number.delete('+'))
  end
end
