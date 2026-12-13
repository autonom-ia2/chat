require 'rails_helper'

# #3836: o envio pela caixa vai no IP que a régua do cadastro conferiu, com o nome mantido para o TLS.
RSpec.describe EmailConexao::ServidorInformado::Entrega do
  let(:entrega) { described_class.new(address: 'smtp.loja.com.br', port: 587, open_timeout: 5) }

  it 'connects to the checked IP and keeps the name' do
    allow(Resolv).to receive(:getaddresses).with('smtp.loja.com.br').and_return(['93.184.216.34'])
    allow(Socket).to receive(:tcp).and_raise(Errno::ECONNREFUSED)

    smtp = entrega.send(:build_smtp_session)

    expect { smtp.start('loja.com.br') }.to raise_error(Errno::ECONNREFUSED)
    expect(Socket).to have_received(:tcp).with('93.184.216.34', 587, nil, nil, connect_timeout: 5)
    expect(smtp.address).to eq('smtp.loja.com.br')
  end

  it 'refuses a server in the internal network before connecting' do
    allow(Resolv).to receive(:getaddresses).with('smtp.loja.com.br').and_return(['10.0.0.7'])
    allow(Socket).to receive(:tcp)

    expect { entrega.send(:build_smtp_session) }.to raise_error(EmailConexao::ServidorInformado::Recusado)
    expect(Socket).not_to have_received(:tcp)
  end
end
