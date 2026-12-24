require 'rails_helper'

RSpec.describe Onboarding::Empresa::Site do
  let(:prazo) { Onboarding::Empresa::Prazo.new(5) }

  before { allow(described_class).to receive(:baixar).and_raise(Autonomia::Prospecting::SafePageFetcher::FetchFailed, 'http_404') }

  def abre(endereco, html)
    pagina = Autonomia::Prospecting::SafePageFetcher::Page.new(body: html, uri: URI.parse(endereco), charset: 'UTF-8', truncated: false)
    allow(described_class).to receive(:baixar).with(endereco).and_return(pagina)
  end

  it 'acha o CNPJ partido em pedaços e recusa o número com dígito errado' do
    abre('https://pneussul.com.br', '<body><p>CNPJ</p><p>81.403.412 / 0001-74</p><p>11.111.111/0001-11</p></body>')

    expect(described_class.ler('pneussul.com.br', prazo).cnpjs).to eq(['81403412000174'])
  end

  it 'sem CNPJ na primeira página, olha a de contato do mesmo site' do
    abre('https://pneussul.com.br', '<body><a href="/contato#mapa">Contato</a><a href="https://outro.com.br/contato">Outro</a></body>')
    abre('https://pneussul.com.br/contato', '<body>CNPJ 81.403.412/0001-74</body>')

    expect(described_class.ler('pneussul.com.br', prazo).cnpjs).to eq(['81403412000174'])
    expect(described_class).not_to have_received(:baixar).with('https://outro.com.br/contato')
  end

  it 'o site que pendura não gasta o tempo do cadastro' do
    stub_const("#{described_class}::TEMPO", 0.5)
    allow(described_class).to receive(:baixar) { sleep 3 }

    expect(described_class.ler('pneussul.com.br', prazo)).to be_nil
    expect(prazo.sobra).to be > 3
  end

  it 'o nome da plataforma da loja não vira o nome da empresa' do
    abre('https://pneussul.com.br', '<head><meta property="og:site_name" content="VTEX"><title>Compre online | Pneus Sul</title></head>')

    expect(described_class.ler('pneussul.com.br', prazo).titulo).to eq('Pneus Sul')
  end

  it 'tira o domínio de qualquer endereço' do
    expect(described_class.dominio_de('https://www.loja.com.br/contato')).to eq('loja.com.br')
    expect(described_class.dominio_de('loja.com.br')).to eq('loja.com.br')
    expect(described_class.dominio_de('não é um site')).to be_nil
    expect(described_class.dominio_de(nil)).to be_nil
  end
end
