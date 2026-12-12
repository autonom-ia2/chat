require 'rails_helper'

RSpec.describe EmailConexao::Descoberta do
  # DNS de mentira: { [nome, tipo] => resposta }; o que não está aqui não tem registro.
  let(:registros) { {} }
  let(:dns) do
    respostas = registros
    Class.new do
      define_method(:call) { |nome, tipo| respostas.fetch([nome, tipo], { status: :ok, records: [] }) }
    end.new
  end
  let(:autoconfig) { instance_double(EmailConexao::Autoconfig, do_dominio: nil, do_thunderbird: nil, falhou?: false) }

  def descobrir(email)
    described_class.new(email, dns: dns, autoconfig: autoconfig).call
  end

  def mx(*hosts)
    { status: :ok, records: hosts.each_with_index.map { |host, indice| [(indice + 1) * 10, host] } }
  end

  it 'recognizes a personal Gmail without asking the DNS' do
    expect(descobrir('Ana.Loja@Gmail.com')).to include(situacao: 'achou', provedor: 'google', entrada: 'google', conta: 'pessoal')
  end

  it 'finds a Brazilian provider by the MX, with the servers and the warnings' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx1.hostinger.com.', 'mx2.hostinger.com.')
    resultado = descobrir('contato@lojaexemplo.com.br')

    expect(resultado).to include(situacao: 'achou', provedor: 'hostinger', etapa: 'mx', entrada: 'senha', confianca: 'alta')
    expect(resultado[:servidores].first).to eq(entrada: { endereco: 'imap.hostinger.com', porta: 993, seguranca: 'ssl', login: 'email' },
                                               saida: { endereco: 'smtp.hostinger.com', porta: 465, seguranca: 'ssl', login: 'email' })
  end

  it 'marks a Google Workspace domain as a company account' do
    registros[['lojaexemplo.com.br', :MX]] = mx('smtp.google.com.')
    expect(descobrir('contato@lojaexemplo.com.br')).to include(provedor: 'google', conta: 'empresa')
  end

  it 'marks a domain on the personal Outlook.com as a personal account' do
    registros[['lojaexemplo.com.br', :MX]] = mx('lojaexemplo-com-br.olc.protection.outlook.com.')
    expect(descobrir('contato@lojaexemplo.com.br')).to include(provedor: 'microsoft', conta: 'pessoal')
  end

  it 'derives the Zoho servers from the datacenter in the MX, the paid one first' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx.zoho.eu.')
    servidores = descobrir('contato@lojaexemplo.com.br')[:servidores]

    expect(servidores.map { |servidor| servidor[:entrada][:endereco] }).to eq(%w[imappro.zoho.eu imap.zoho.eu])
  end

  it 'follows the SPF when a security filter is in front of the provider' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx0a-001.pphosted.com.')
    registros[['lojaexemplo.com.br', :TXT]] = { status: :ok, records: ['v=spf1 include:spf.protection.outlook.com -all'] }

    expect(descobrir('contato@lojaexemplo.com.br')).to include(provedor: 'microsoft', etapa: 'spf', conta: 'empresa')
  end

  it 'says the address only forwards when the domain uses Cloudflare Email Routing' do
    registros[['lojaexemplo.com.br', :MX]] = mx('route1.mx.cloudflare.net.')
    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'so_repassa')
  end

  it 'tells a domain that does not exist from one without MX' do
    registros[['lojaexemplo.com.br', :MX]] = { status: :nxdomain, records: [] }
    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'sem_email', motivo: 'dominio_nao_existe')
    expect(descobrir('contato@semmx.com.br')).to eq(situacao: 'sem_email', motivo: 'sem_mx')
  end

  it 'uses the configuration the domain publishes when the list does not know the MX' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mail.lojaexemplo.com.br.')
    servidor = { entrada: { endereco: 'mail.lojaexemplo.com.br', porta: 993, seguranca: 'ssl', login: 'email' },
                 saida: { endereco: 'mail.lojaexemplo.com.br', porta: 465, seguranca: 'ssl', login: 'email' } }
    allow(autoconfig).to receive(:do_dominio).with('lojaexemplo.com.br').and_return(nome: 'cPanel', servidor: servidor)

    expect(descobrir('contato@lojaexemplo.com.br')).to include(situacao: 'achou', etapa: 'autoconfig', nome: 'cPanel', servidores: [servidor])
  end

  it 'asks the Thunderbird base by the MX domain, filling in the address domain' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx-vip-01.hospedagem-exemplo.net.')
    servidor = { entrada: { endereco: 'imap.hospedagem-exemplo.net', porta: 993, seguranca: 'ssl', login: 'email' },
                 saida: { endereco: 'smtp.hospedagem-exemplo.net', porta: 465, seguranca: 'ssl', login: 'email' } }
    allow(autoconfig).to receive(:do_thunderbird).with('hospedagem-exemplo.net', 'lojaexemplo.com.br')
                                                 .and_return(nome: nil, servidor: servidor)

    expect(descobrir('contato@lojaexemplo.com.br')).to include(etapa: 'thunderbird', servidores: [servidor])
  end

  it 'uses the SRV records when nothing else answers' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx.outro-exemplo.net.')
    registros[['_imaps._tcp.lojaexemplo.com.br', :SRV]] = { status: :ok, records: [[0, 1, 993, 'imap.outro-exemplo.net.']] }
    registros[['_submission._tcp.lojaexemplo.com.br', :SRV]] = { status: :ok, records: [[0, 1, 587, 'smtp.outro-exemplo.net.']] }

    resultado = descobrir('contato@lojaexemplo.com.br')
    expect(resultado).to include(etapa: 'srv', confianca: 'media')
    expect(resultado[:servidores].first[:saida]).to eq(endereco: 'smtp.outro-exemplo.net', porta: 587, seguranca: 'starttls', login: 'email')
  end

  it 'guesses the site own server with low confidence' do
    registros[['lojaexemplo.com.br', :MX]] = mx('lojaexemplo.com.br.')
    resultado = descobrir('contato@lojaexemplo.com.br')

    expect(resultado).to include(provedor: 'proprio', etapa: 'palpite', confianca: 'baixa')
    expect(resultado[:servidores].map { |servidor| servidor[:entrada][:endereco] }).to eq(%w[lojaexemplo.com.br mail.lojaexemplo.com.br])
  end

  it 'ignores an MX name that makes no sense when guessing the own server' do
    registros[['lojaexemplo.com.br', :MX]] = mx('_mail.lojaexemplo.com.br.')
    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'sem_email', motivo: 'sem_mx')
  end

  it 'keeps the answer for a short time when a step failed for a network reason' do
    registros[['lojaexemplo.com.br', :MX]] = mx('mx.outro-exemplo.net.')
    registros[['_imaps._tcp.lojaexemplo.com.br', :SRV]] = { status: :timeout, records: [] }
    allow(Rails.cache).to receive(:write)

    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'nao_achou', avisos: [])
    expect(Rails.cache).to have_received(:write).with(anything, anything, expires_in: described_class::VALIDADE_INCOMPLETA)
  end

  it 'says nothing was found, with the filter warning' do
    registros[['lojaexemplo.com.br', :MX]] = mx('eu-smtp-inbound-1.mimecast.com.')
    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'nao_achou', avisos: %w[filtro_de_seguranca])
  end

  it 'does not keep the answer when the DNS does not respond' do
    registros[['lojaexemplo.com.br', :MX]] = { status: :timeout, records: [] }
    allow(Rails.cache).to receive(:write)

    expect(descobrir('contato@lojaexemplo.com.br')).to eq(situacao: 'indisponivel')
    expect(Rails.cache).not_to have_received(:write)
  end

  it 'refuses what is not an email address' do
    %w[semarroba @lojaexemplo.com.br contato@ contato@localhost contato@-x.com].each do |email|
      expect(descobrir(email)).to eq(situacao: 'email_invalido')
    end
  end
end
