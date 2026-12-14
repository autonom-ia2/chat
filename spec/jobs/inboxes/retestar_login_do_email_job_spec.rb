require 'rails_helper'

RSpec.describe Inboxes::RetestarLoginDoEmailJob do
  let(:channel) { create(:channel_email, :imap_email) }
  let(:imap) { instance_double(Net::IMAP, disconnect: nil, disconnected?: false) }

  before do
    allow(EmailConexao::ServidorInformado).to receive(:imap).and_return(imap)
    channel.queda!('login_recusado')
  end

  it 'clears the mark when the login passes again' do
    allow(Imap::Authentication).to receive(:authenticate!)

    described_class.perform_now(channel)

    expect(channel.reauthorization_required?).to be false
  end

  it 'keeps the mark while the server still refuses the login' do
    texto = Net::IMAP::ResponseText.new(Net::IMAP::ResponseCode.new('AUTHENTICATIONFAILED', nil), 'Invalid credentials')
    allow(Imap::Authentication).to receive(:authenticate!)
      .and_raise(Imap::LoginRecusado.new(Net::IMAP::TaggedResponse.new('A1', 'NO', texto, '')))

    described_class.perform_now(channel)

    expect(channel.motivo_da_queda).to eq('login_recusado')
  end

  it 'does not test a mailbox that fell for another reason' do
    channel.reauthorized!
    channel.queda!('servidor_recusado')

    described_class.perform_now(channel)

    expect(EmailConexao::ServidorInformado).not_to have_received(:imap)
  end

  # #3794: a caixa de senha marcada pelo contador antigo, sem motivo, parou por login recusado e é testada de novo.
  it 'retests a password mailbox marked without a reason' do
    channel.reauthorized!
    channel.prompt_reauthorization!
    allow(Imap::Authentication).to receive(:authenticate!)

    described_class.perform_now(channel)

    expect(channel.reauthorization_required?).to be false
  end
end
