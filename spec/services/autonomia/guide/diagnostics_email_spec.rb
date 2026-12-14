require 'rails_helper'

# #3836: a caixa de senha que caiu por servidor recusado aparece para o dono no Guia, com o caminho do conserto.
describe Autonomia::Guide::Diagnostics do
  # Fora do imap.gmail.com: esse endereço é tratado como Google antigo (legacy_google?) e cai no outro ramo do Guia.
  let(:channel) { create(:channel_email, :imap_email, imap_address: 'imap.provedor.example') }
  let(:account) { channel.account }
  let(:user) { create(:user, account: account, role: :administrator) }

  def findings
    described_class.run('channel', account: account, user: user).select { |text| text.include?('servidor de e-mail não é aceito') }
  end

  it 'says the server address is refused and where to fix it' do
    channel.queda!('servidor_recusado')

    expect(findings.size).to eq(1)
    expect(findings.first).to include('IMAP', 'SMTP', 'Configurações da caixa')
  end

  # #3715: a senha de envio recusada também aparece, com o botão da tela do canal.
  it 'says the replies are not going out when the sending password is refused' do
    channel.envio_recusado!

    texts = described_class.run('channel', account: account, user: user).select { |text| text.include?('senha de envio') }
    expect(texts.size).to eq(1)
    expect(texts.first).to include('Colocar a senha de envio', 'Enviar de novo')
  end

  it 'says nothing for a mailbox that fell for another reason' do
    channel.queda!('login_recusado')

    expect(findings).to be_empty
  end
end
