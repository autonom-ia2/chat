require 'rails_helper'

# #3543 — o site colado na base é lido inteiro: a página colada e as outras do mesmo site (sitemap ou links da página),
# até 20 páginas e ~300 mil caracteres, 1 material com uma seção por página. O robots.txt não limita a leitura (decisão
# do Rodrigo, 10/12/2026), e a leitura é educada: uma por vez, User-Agent honesto, 429/503 e Retry-After respeitados.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Site do
  let(:raiz) { 'https://93.184.216.34' }
  let(:account) { create(:account) }
  let(:agent) { Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'support') }
  let(:metadata) { { 'site' => { 'lidas' => [] } } }
  let(:source) do
    Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: "#{raiz}/?utm_source=ig",
                                      external_link: "#{raiz}/?utm_source=ig", status: :pending, metadata: metadata)
  end
  let(:pedidos) { [] }
  # A página colada é pedida pelo endereço colado, com os parâmetros; as outras, pelo endereço limpo.
  let(:colada_em) { "#{raiz}/?utm_source=ig" }
  let(:colada) do
    '<html><head><title>Loja da Maria</title></head><body><nav><a href="/planos">Planos</a><a href="/contato#mapa">Contato</a>' \
      '<a href="https://outro.com.br/x">Parceiro</a><a href="/cardapio.pdf">Cardápio</a></nav>' \
      '<h1>Bem-vinda</h1><p>Vendemos bolos caseiros.</p></body></html>'
  end

  before do
    account.enable_features!('rag_site_todo')
    allow(Autonomia::Agents::Knowledge::Processors::Site::Busca).to receive(:new).and_wrap_original do |original|
      original.call.tap { |busca| allow(busca).to receive(:esperar) }
    end
  end

  # `paginas`: endereço → HTML, XML, texto, o erro que o SafeFetch levantaria ou um bloco que devolve um deles. O que não
  # está no mapa responde 404.
  def servir(paginas)
    allow(SafeFetch).to receive(:fetch) do |url, **_opcoes, &bloco|
      pedidos << url
      resposta = paginas.fetch(url) { SafeFetch::HttpError.new('404 Not Found', status: 404) }
      resposta = resposta.call if resposta.respond_to?(:call)
      raise resposta if resposta.is_a?(Exception)

      tipo = url.end_with?('.xml') ? 'application/xml' : 'text/html'
      bloco.call(SafeFetch::Result.new(tempfile: StringIO.new(resposta.b), filename: 'p', content_type: tipo, url: url,
                                       charset: 'utf-8'))
    end
  end

  def ler
    source.begin_ingestion!
    texto = described_class.new(source).extract
    [texto, source.site]
  end

  def sitemap(*caminhos)
    locais = caminhos.map { |caminho| "<url><loc>#{raiz}#{caminho}</loc></url>" }.join
    %(<?xml version="1.0"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">#{locais}</urlset>)
  end

  it 'is the reader only for the base of a common agent with the flag on', :aggregate_failures do
    dispatcher = Autonomia::Agents::Knowledge::Processors::Dispatcher
    expect(dispatcher.for(source)).to be_a(described_class)

    account.disable_features!('rag_site_todo')
    expect(dispatcher.for(source.reload)).to be_an_instance_of(Autonomia::Agents::Knowledge::Processors::Link)
  end

  it 'reads the pasted page and the links of it from the same site, one section per page, with the real title' do
    servir(colada_em => colada, "#{raiz}/planos" => '<h1>Planos e preços</h1><p>Bolo de cenoura: R$ 40.</p>',
           "#{raiz}/contato" => '<p>WhatsApp 11 99999-0000.</p>')

    texto, site = ler

    expect(site['lidas']).to eq([{ 'titulo' => 'Loja da Maria', 'url' => "#{raiz}/" },
                                 { 'titulo' => nil, 'url' => "#{raiz}/contato" },
                                 { 'titulo' => 'Planos e preços', 'url' => "#{raiz}/planos" }])
    expect(site).to include('total' => 3, 'teto' => 20)
    expect(site.keys).not_to include('de_fora', 'caiu', 'so_achei_esta')
    # A página sem <title> nem h1 vai com a última parte do endereço como está.
    expect(texto).to include("contato\n\nWhatsApp 11 99999-0000.", "Planos e preços\n\n", 'Vendemos bolos caseiros.')
    expect(pedidos).not_to include('https://outro.com.br/x', "#{raiz}/cardapio.pdf")
  end

  it 'reads the sitemap first, below the pasted path, the shortest paths first, even when robots.txt forbids' do
    source.update!(reference: "#{raiz}/guias", external_link: "#{raiz}/guias")
    servir("#{raiz}/guias" => '<title>Guias</title><p>Todos os guias.</p>',
           "#{raiz}/robots.txt" => "User-agent: *\nDisallow: /\nSitemap: #{raiz}/mapa.xml",
           "#{raiz}/mapa.xml" => sitemap('/guias/bolos/cenoura', '/guias/festas', '/precos', '/guias'),
           "#{raiz}/guias/festas" => '<title>Festas</title><p>Bolo de festa.</p>',
           "#{raiz}/guias/bolos/cenoura" => '<title>Bolo de cenoura</title><p>Receita.</p>')

    _, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/guias", "#{raiz}/guias/festas", "#{raiz}/guias/bolos/cenoura"])
    expect(pedidos).not_to include("#{raiz}/precos")
  end

  it 'resolves a relative link against the pasted folder, and the folder index.html is the folder itself' do
    source.update!(reference: "#{raiz}/guias/", external_link: "#{raiz}/guias/")
    servir("#{raiz}/guias/" => '<title>Guias</title><a href="precos">Preços</a><a href="index.html">Início</a><p>Guias.</p>',
           "#{raiz}/guias/precos" => '<title>Preços</title><p>R$ 40.</p>')

    _, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/guias/", "#{raiz}/guias/precos"])
    expect(pedidos).not_to include("#{raiz}/guias/index.html")
  end

  it 'asks nothing more of the site after it asks for a long pause, not even the robots.txt' do
    servir(colada_em => colada,
           "#{raiz}/sitemap.xml" => SafeFetch::HttpError.new('429 Too Many Requests', status: 429, retry_after: '600'))

    freeze_time do
      _, site = ler

      expect(pedidos).to eq([colada_em, "#{raiz}/sitemap.xml"])
      expect(site['caiu'].pluck('url')).to eq(["#{raiz}/contato", "#{raiz}/planos"])
      expect(site['nova_tentativa_em']).to eq(10.minutes.from_now.iso8601)
    end
  end

  it 'reads one page at a time, saying who it is and refusing a redirect to another host' do
    servir(colada_em => colada, "#{raiz}/planos" => '<p>Planos.</p>',
           "#{raiz}/contato" => SafeFetch::CrossOriginRedirectError.new(destino: 'https://outro.com.br/contato'))

    _, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/", "#{raiz}/planos"])
    expect(site['nao_lidas']).to eq([{ 'titulo' => nil, 'url' => "#{raiz}/contato", 'motivo' => 'redireciona' }])
    expect(site['total']).to eq(2)
    expect(pedidos).not_to include('https://outro.com.br/contato')
    expect(SafeFetch).to have_received(:fetch)
      .with("#{raiz}/planos", hash_including(cross_origin_redirects: false, headers: { 'User-Agent' => 'AutonomiaAgentBot/1.0' }))
  end

  # #3665 — o hub2you.ai: o sitemap lista "/sobre/", e "/sobre" (sem a barra) responde 301 para http://hub2you.ai/sobre/.
  it 'asks for each page as the sitemap lists it, with the trailing slash, and every page of the plan is accounted for' do
    sem_barra = SafeFetch::CrossOriginRedirectError.new(destino: 'http://93.184.216.34/sobre/')
    servir(colada_em => colada, "#{raiz}/sitemap.xml" => sitemap('/', '/sobre/', '/agentes/seguro-auto/'),
           "#{raiz}/sobre/" => '<title>Sobre</title><p>Quem somos.</p>', "#{raiz}/sobre" => sem_barra,
           "#{raiz}/agentes/seguro-auto/" => '<title>Seguro auto</title><p>Cotação.</p>')

    texto, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/", "#{raiz}/sobre/", "#{raiz}/agentes/seguro-auto/"])
    expect(site['total']).to eq(3)
    expect(texto).to include('Quem somos.', 'Cotação.')
    expect(pedidos).not_to include("#{raiz}/sobre", "#{raiz}/agentes/seguro-auto")
  end

  it 'reads the https of a redirect to http on the same host, and never asks in http' do
    servir(colada_em => colada, "#{raiz}/planos/" => '<title>Planos</title><p>R$ 40.</p>', "#{raiz}/contato" => '<p>Fone.</p>',
           "#{raiz}/planos" => SafeFetch::CrossOriginRedirectError.new(destino: 'http://93.184.216.34/planos/'))

    texto, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/", "#{raiz}/contato", "#{raiz}/planos/"])
    expect(texto).to include('R$ 40.')
    expect(pedidos).to include("#{raiz}/planos/")
    expect(pedidos).not_to include('http://93.184.216.34/planos/')
  end

  it 'does not loop on a site that only lives in http: the page is not read, with the reason' do
    servir(colada_em => colada, "#{raiz}/contato" => '<p>Fone.</p>',
           "#{raiz}/planos" => SafeFetch::CrossOriginRedirectError.new(destino: 'http://93.184.216.34/planos'))

    _, site = ler

    expect(pedidos.count("#{raiz}/planos")).to eq(1)
    expect(site['nao_lidas']).to eq([{ 'titulo' => nil, 'url' => "#{raiz}/planos", 'motivo' => 'redireciona' }])
  end

  it 'keeps the page that is not a page of the site, and the one without text, with the reason, out of the count' do
    servir(colada_em => colada, "#{raiz}/contato" => '<html><body><script>var x = 1;</script></body></html>',
           "#{raiz}/planos" => SafeFetch::UnsupportedContentTypeError.new('image/png'))

    _, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/"])
    expect(site['nao_lidas']).to eq([{ 'titulo' => nil, 'url' => "#{raiz}/contato", 'motivo' => 'sem_texto' },
                                     { 'titulo' => nil, 'url' => "#{raiz}/planos", 'motivo' => 'nao_e_pagina' }])
    expect(site['total']).to eq(1)
    expect(site).not_to include('so_achei_esta')
  end

  it 'stops at 20 pages and leaves the rest out, for the card "li 20 de N"' do
    caminhos = (1..25).map { |numero| "/p#{numero.to_s.rjust(2, '0')}" }
    servir({ colada_em => '<title>Início</title><p>Oi.</p>', "#{raiz}/sitemap.xml" => sitemap(*caminhos) }
             .merge(caminhos.to_h { |caminho| ["#{raiz}#{caminho}", "<title>#{caminho}</title><p>Texto.</p>"] }))

    _, site = ler

    expect(site['lidas'].size).to eq(20)
    expect(site['de_fora'].pluck('url')).to eq(caminhos.last(6).map { |caminho| "#{raiz}#{caminho}" })
    expect(site).to include('total' => 26, 'motivo_de_fora' => 'paginas')
    expect(source.paginas_de_fora).to eq('texto_alem_do_teto' => 6, 'paginas_total' => 26)
    expect(pedidos).not_to include("#{raiz}/p20")
  end

  it 'leaves out the page that would pass the character ceiling, and says it was the size' do
    stub_const("#{described_class}::TETO_DE_CARACTERES", 60)
    servir(colada_em => colada, "#{raiz}/contato" => "<p>#{'a' * 80}</p>", "#{raiz}/planos" => '<p>Curta.</p>')

    _, site = ler

    expect(site['lidas'].pluck('url')).to eq(["#{raiz}/"])
    expect(site).to include('motivo_de_fora' => 'tamanho')
    expect(site['de_fora'].pluck('url')).to eq(["#{raiz}/contato", "#{raiz}/planos"])
  end

  it 'keeps the other pages when one does not open, and tries it again by itself in an hour; a page that does not exist is skipped' do
    servir(colada_em => colada, "#{raiz}/contato" => SafeFetch::TotalTimeoutError.new('prazo'),
           "#{raiz}/planos" => SafeFetch::HttpError.new('404 Not Found', status: 404))

    freeze_time do
      texto, site = ler

      expect(texto).to include('Vendemos bolos caseiros.')
      expect(site['caiu']).to eq([{ 'titulo' => nil, 'url' => "#{raiz}/contato" }])
      expect(site['nao_lidas']).to eq([{ 'titulo' => nil, 'url' => "#{raiz}/planos", 'motivo' => 'nao_existe' }])
      expect(site['nova_tentativa_em']).to eq(1.hour.from_now.iso8601)
      expect(site['total']).to eq(2)
    end
  end

  it 'stops when the site asks for a pause, and tries again at the time it asked (Retry-After)' do
    servir(colada_em => colada,
           "#{raiz}/contato" => SafeFetch::HttpError.new('429 Too Many Requests', status: 429, retry_after: '600'))

    freeze_time do
      _, site = ler

      expect(site['caiu'].pluck('url')).to eq(["#{raiz}/contato", "#{raiz}/planos"])
      expect(site['nova_tentativa_em']).to eq(10.minutes.from_now.iso8601)
      expect(pedidos).not_to include("#{raiz}/planos")
    end
  end

  it 'waits a short Retry-After and asks once more' do
    tentativas = 0
    contato = lambda do
      tentativas += 1
      tentativas == 1 ? SafeFetch::HttpError.new('503 Service Unavailable', status: 503, retry_after: '5') : '<p>Contato.</p>'
    end
    servir(colada_em => colada, "#{raiz}/contato" => contato, "#{raiz}/planos" => '<p>Planos.</p>')

    _, site = ler

    expect(tentativas).to eq(2)
    expect(site['lidas'].pluck('url')).to include("#{raiz}/contato")
  end

  it 'waits a short Retry-After on the sitemap too, and goes on reading the pages' do
    tentativas = 0
    sitemap = lambda do
      tentativas += 1
      status = tentativas == 1 ? 429 : 404
      SafeFetch::HttpError.new(status.to_s, status: status, retry_after: '5')
    end
    servir(colada_em => colada, "#{raiz}/sitemap.xml" => sitemap, "#{raiz}/planos" => '<p>Planos.</p>')

    _, site = ler

    expect(tentativas).to eq(2)
    expect(site['lidas'].pluck('url')).to include("#{raiz}/planos")
  end

  it 'stops at a pause without Retry-After instead of asking again at once' do
    servir(colada_em => colada, "#{raiz}/contato" => SafeFetch::HttpError.new('503 Service Unavailable', status: 503))

    _, site = ler

    expect(pedidos.count("#{raiz}/contato")).to eq(1)
    expect(site['caiu'].pluck('url')).to include("#{raiz}/contato")
  end

  context 'when this reading is the retry by itself' do
    let(:metadata) { { 'site' => { 'lidas' => [], 'tentativa_sozinha' => true } } }

    it 'gives the page that fails again to the person, without a new time' do
      servir(colada_em => colada, "#{raiz}/contato" => SafeFetch::FetchError.new('caiu'), "#{raiz}/planos" => '<p>P.</p>')

      _, site = ler

      expect(site).to include('desistiu' => true)
      expect(site.keys).not_to include('nova_tentativa_em', 'tentativa_sozinha')
    end
  end

  context 'when the person chose only the pasted page' do
    let(:metadata) { { 'site' => { 'lidas' => [], 'so_a_colada' => true, 'total' => 12 } } }

    it 'reads only it and keeps the total the site had' do
      servir(colada_em => colada)

      _, site = ler

      expect(pedidos).to eq(["#{raiz}/?utm_source=ig"])
      expect(site).to include('so_a_colada' => true, 'total' => 12)
      expect(site['lidas'].size).to eq(1)
    end
  end

  context 'when it is the "read the ones left out" of another site' do
    let(:origem) do
      de_fora = [{ 'titulo' => nil, 'url' => "#{raiz}/blog/a" }, { 'titulo' => nil, 'url' => 'https://outro.com.br/b' }]
      Autonomia::Agents::Source.create!(account: account, agent: agent, source_type: 'link', reference: "#{raiz}/",
                                        status: :ready, metadata: { 'site' => { 'de_fora' => de_fora } })
    end
    let(:metadata) { { 'site' => { 'lidas' => [], 'continua_de' => origem.id } } }

    it 'reads only the pages left out of the origin, from the same site, without the pasted page' do
      servir("#{raiz}/blog/a" => '<title>Post A</title><p>Texto do post.</p>')

      texto, site = ler

      expect(pedidos).to eq(["#{raiz}/blog/a"])
      expect(site['lidas']).to eq([{ 'titulo' => 'Post A', 'url' => "#{raiz}/blog/a" }])
      expect(site['continua_de']).to eq(origem.id)
      expect(texto).to include('Texto do post.')
    end
  end

  it 'fails as today when the pasted page does not open' do
    servir(colada_em => SafeFetch::HttpError.new('403 Forbidden', status: 403))

    expect { ler }.to raise_error(Autonomia::Agents::Knowledge::Processors::Base::ExtractionError, 'http_error: 403 Forbidden')
  end

  context 'with the cut by structure on' do
    before { account.enable_features!('rag_corte_formatos') }

    it 'gives each page as a top section, and every block of it carries its address' do
      servir(colada_em => colada, "#{raiz}/planos" => '<title>Planos</title><h2>Bolos</h2><p>R$ 40.</p>',
             "#{raiz}/contato" => '<p>Fone.</p>')

      ler

      titulos = source.blocos.select { |bloco| bloco[:tipo] == :titulo && bloco[:nivel].zero? }
      expect(titulos.map { |bloco| [bloco[:texto], bloco[:endereco]] })
        .to eq([['Loja da Maria', "#{raiz}/"], ['contato', "#{raiz}/contato"], ['Planos', "#{raiz}/planos"]])
      expect(source.blocos).to all(include(:endereco))
      # O <title> é o nome da seção, não vira um trecho só com ele.
      expect(source.blocos.reject { |bloco| bloco[:tipo] == :titulo }.pluck(:texto)).not_to include('Planos', 'Loja da Maria')
    end
  end
end
