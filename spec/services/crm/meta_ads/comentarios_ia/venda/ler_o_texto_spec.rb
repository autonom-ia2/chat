require 'rails_helper'

# #4010: o preço e o link do texto da dona, letra por letra. A IA e os sites são simulados.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::LerOTexto do
  include_context 'with a venda na conversa'

  let(:url) { 'https://api.openai.com/v1/responses' }
  let(:texto) { 'Mentoria por R$ 497 ou 12x de R$ 49,90. Entre em casalume.example/mentoria.' }

  # O cliente da IA também confere o endereço dele no DNS antes de chamar (ApiBaseGuard).
  let(:dns) { %w[api.openai.com casalume.example www.casalume.example].index_with { ['93.184.216.34'] } }

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow(Resolv).to receive(:getaddresses) { |site| dns.fetch(site, []) }
  end

  def ia_aponta(prices: [], links: [])
    stub_request(:post, url).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { id: 'resp_1', output_text: { prices: prices, links: links }.to_json, usage: { input_tokens: 90, output_tokens: 20 } }.to_json
    )
  end

  def pagina(endereco, status: 200)
    stub_request(:get, endereco).to_return(status: status, body: '<html></html>', headers: { 'Content-Type' => 'text/html' })
  end

  def nenhuma_abre
    %w[https://casalume.example http://casalume.example].each { |site| pagina("#{site}/mentoria", status: 404) }
  end

  def ler(escrito = texto)
    described_class.new(account: account, texto: escrito).call
  end

  def trechos(lido, kind)
    lido.excerpts.select { |trecho| trecho['kind'] == kind }.pluck('text')
  end

  it 'guarda o preço e o link iguais ao texto', :aggregate_failures do
    ia_aponta(prices: ['R$ 497', '12x de R$ 49,90'], links: ['casalume.example/mentoria'])
    pagina('https://casalume.example/mentoria')

    lido = ler

    expect(trechos(lido, 'price')).to eq(['R$ 497', '12x de R$ 49,90'])
    expect(trechos(lido, 'link')).to eq(['casalume.example/mentoria'])
    expect(lido.broken_link).to be(false)
  end

  it 'o que a IA inventou, mudou ou cortou no meio não vale' do
    ia_aponta(prices: ['R$ 49', 'R$ 500', 'R$497', 'R$ 497'], links: ['casalume.example', 'outro.example'])

    lido = ler

    expect(lido).to have_attributes(excerpts: [{ 'kind' => 'price', 'text' => 'R$ 497' }], broken_link: false)
  end

  it 'o preço cortado na grandeza ou na moeda não vale' do
    ia_aponta(prices: ['R$ 97', '97'])
    expect(ler('Casa por R$ 97 mil').excerpts).to eq([])

    ia_aponta(prices: ['R$ 97 mil'])
    expect(trechos(ler('A casa sai por R$ 97 mil'), 'price')).to eq(['R$ 97 mil'])
  end

  it 'a barra do fim que a IA tirou volta como a dona escreveu' do
    ia_aponta(links: ['https://casalume.example/curso'])
    pagina('https://casalume.example/curso/')

    expect(trechos(ler('Curso: https://casalume.example/curso/'), 'link')).to eq(['https://casalume.example/curso/'])
  end

  describe 'o link' do
    before { ia_aponta(links: ['casalume.example/mentoria']) }

    let(:vale) { { excerpts: [{ 'kind' => 'link', 'text' => 'casalume.example/mentoria' }], broken_link: false } }
    let(:quebrado) { { excerpts: [{ 'kind' => 'broken_link', 'text' => 'casalume.example/mentoria' }], broken_link: true } }

    it 'que só abre com http vale' do
      pagina('https://casalume.example/mentoria', status: 404)
      pagina('http://casalume.example/mentoria')

      expect(ler).to have_attributes(vale)
    end

    it 'que não existe fica anotado, e a tela avisa, mesmo que com www abra' do
      nenhuma_abre
      pagina('https://www.casalume.example/mentoria')

      expect(ler).to have_attributes(quebrado)
    end

    it 'colado a um emoji vale' do
      pagina('https://casalume.example/mentoria')

      expect(trechos(ler('Entre 👉casalume.example/mentoria'), 'link')).to eq(['casalume.example/mentoria'])
    end

    it 'com acento no endereço é aberto como o navegador abre' do
      ia_aponta(links: ['casalume.example/promoção'])
      pagina('https://casalume.example/promo%C3%A7%C3%A3o')

      expect(trechos(ler('Veja casalume.example/promoção'), 'link')).to eq(['casalume.example/promoção'])
    end

    it 'de rede interna nunca é aberto' do
      dns['casalume.example'] = ['127.0.0.1']

      expect(ler).to have_attributes(quebrado)
    end

    it 'de site que recusa robô, demora ou responde fora do padrão vale', :aggregate_failures do
      pagina('https://casalume.example/mentoria', status: 403)
      expect(ler).to have_attributes(vale)
      [Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, OpenSSL::SSL::SSLError, Net::HTTPBadResponse].each do |erro|
        stub_request(:get, 'https://casalume.example/mentoria').to_raise(erro)
        expect(ler).to have_attributes(vale), erro.name
      end
    end

    it 'de domínio que não existe, ou que recusa a conexão, é quebrado', :aggregate_failures do
      %w[https http].each { |esquema| stub_request(:get, "#{esquema}://casalume.example/mentoria").to_raise(Errno::ECONNREFUSED) }
      expect(ler).to have_attributes(quebrado)

      dns.delete('casalume.example')
      allow(Addrinfo).to receive(:getaddrinfo).and_raise(sem_dns(Socket::EAI_NONAME))
      expect(ler).to have_attributes(quebrado)
    end

    it 'com o DNS fora do ar vale: não prova nada' do
      dns.delete('casalume.example')
      allow(Addrinfo).to receive(:getaddrinfo).and_raise(sem_dns(Socket::EAI_AGAIN))

      expect(ler).to have_attributes(vale)
    end

    it 'que leva a um caminho relativo ou a um aplicativo vale', :aggregate_failures do
      ['inicio.html', 'intent://curso'].each do |destino|
        stub_request(:get, 'https://casalume.example/mentoria').to_return(status: 302, headers: { 'Location' => destino })
        expect(ler).to have_attributes(vale), destino
      end
    end

    def sem_dns(codigo)
      Socket::ResolutionError.new('sem resposta').tap { |erro| allow(erro).to receive(:error_code).and_return(codigo) }
    end
  end

  it 'o preço por hora, escrito sem a moeda, é preço' do
    ia_aponta(prices: ['150'])

    expect(trechos(ler('Consultoria 150 hora'), 'price')).to eq(['150'])
  end

  it 'o mesmo texto não gasta outra ida à IA, e o link é conferido de novo', :aggregate_failures do
    pedido = ia_aponta(links: ['casalume.example/mentoria'])
    nenhuma_abre
    expect(ler.broken_link).to be(true)

    pagina('https://casalume.example/mentoria')
    expect(ler.broken_link).to be(false)

    expect(pedido).to have_been_requested.once
  end

  it 'a IA fora do ar ou uma resposta quebrada dão lista vazia, e não ficam guardadas', :aggregate_failures do
    stub_request(:post, url).to_timeout
    expect(ler).to have_attributes(excerpts: [], broken_link: false)
    stub_request(:post, url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { output_text: '{' }.to_json)
    expect(ler.excerpts).to eq([])

    ia_aponta(prices: ['R$ 497'])
    expect(trechos(ler, 'price')).to eq(['R$ 497'])
  end

  it 'sem a chave de IA da conta, não chama a IA' do
    pedido = ia_aponta(prices: ['R$ 497'])
    Integrations::Hook.where(account: account).delete_all

    expect(ler.excerpts).to eq([])
    expect(pedido).not_to have_been_requested
  end
end
