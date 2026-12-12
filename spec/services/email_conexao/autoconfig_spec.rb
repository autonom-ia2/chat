require 'rails_helper'

RSpec.describe EmailConexao::Autoconfig do
  let(:xml) do
    <<~XML
      <?xml version="1.0"?>
      <clientConfig version="1.1">
        <emailProvider id="hospedagem-exemplo.net">
          <displayName>Hospedagem Exemplo</displayName>
          <incomingServer type="pop3">
            <hostname>pop.%EMAILDOMAIN%</hostname><port>995</port><socketType>SSL</socketType>
            <authentication>password-cleartext</authentication>
          </incomingServer>
          <incomingServer type="imap">
            <hostname>imap.%EMAILDOMAIN%</hostname><port>143</port><socketType>plain</socketType>
            <authentication>password-cleartext</authentication>
          </incomingServer>
          <incomingServer type="imap">
            <hostname>imap.%EMAILDOMAIN%</hostname><port>993</port><socketType>SSL</socketType>
            <username>%EMAILLOCALPART%</username><authentication>password-cleartext</authentication>
          </incomingServer>
          <outgoingServer type="smtp">
            <hostname>smtp.hospedagem-exemplo.net</hostname><port>587</port><socketType>STARTTLS</socketType>
            <username>%EMAILADDRESS%</username><authentication>password-cleartext</authentication>
          </outgoingServer>
        </emailProvider>
      </clientConfig>
    XML
  end

  it 'reads the encrypted IMAP and SMTP with password, skipping POP and plain text' do
    expect(described_class.new.interpretar(xml, 'lojaexemplo.com.br')).to eq(
      nome: 'Hospedagem Exemplo',
      servidor: { entrada: { endereco: 'imap.lojaexemplo.com.br', porta: 993, seguranca: 'ssl', login: 'parte_local' },
                  saida: { endereco: 'smtp.hospedagem-exemplo.net', porta: 587, seguranca: 'starttls', login: 'email' } }
    )
  end

  it 'ignores a configuration that only offers OAuth or a server name that makes no sense' do
    so_oauth = xml.gsub('password-cleartext', 'OAuth2')
    nome_torto = xml.gsub('smtp.hospedagem-exemplo.net', 'smtp exemplo/../x')

    expect(described_class.new.interpretar(so_oauth, 'lojaexemplo.com.br')).to be_nil
    expect(described_class.new.interpretar(nome_torto, 'lojaexemplo.com.br')).to be_nil
  end

  it 'returns nil when the address does not exist, as a final answer' do
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404', status: 404))
    autoconfig = described_class.new

    expect(autoconfig.do_thunderbird('lojaexemplo.com.br')).to be_nil
    expect(autoconfig).not_to be_falhou
  end

  it 'returns nil and marks the failure when the server breaks the protocol or times out' do
    allow(SafeFetch).to receive(:fetch).and_raise(Net::HTTPBadResponse)
    autoconfig = described_class.new

    expect(autoconfig.do_dominio('lojaexemplo.com.br')).to be_nil
    expect(autoconfig).to be_falhou
  end
end
