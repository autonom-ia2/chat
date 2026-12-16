require 'rails_helper'

# #3930 — o servidor abre a página do site do canal e diz se o código do chat está lá. O endereço vem de uma pessoa: os
# casos de rede interna ficam todos aqui, pelo SafeFetch de verdade (só o DNS e o site são falsos).
describe Widget::PaginaDoSite do
  let(:site) { 'https://loja.example.com' }
  let(:canal) { create(:channel_widget, website_url: site) }
  let(:html) { { 'Content-Type' => 'text/html; charset=utf-8' } }
  let(:publico) { '93.184.216.34' }

  around { |example| with_modified_env(FRONTEND_URL: 'https://app.example.com') { example.run } }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return([publico])
  end

  def pagina(corpo)
    "<html><head><title>Loja</title></head><body>#{corpo}</body></html>"
  end

  def servir(corpo, url: site, headers: html, status: 200)
    stub_request(:get, url).to_return(status: status, body: corpo, headers: headers)
  end

  def conferir
    described_class.new(canal).conferir
  end

  describe 'o que a página traz' do
    it 'acha o código do canal' do
      servir(pagina("<p>Olá</p>#{canal.web_widget_script}"))

      expect(conferir).to eq('codigo_na_pagina')
    end

    it 'acha o código numa página com acento mal codificado' do
      servir(pagina("Promo\xE7\xE3o #{canal.web_widget_script}".b), headers: { 'Content-Type' => 'text/html' })

      expect(conferir).to eq('codigo_na_pagina')
    end

    it 'reconhece o código de outro canal da plataforma' do
      servir(pagina(create(:channel_widget).web_widget_script))

      expect(conferir).to eq('codigo_de_outro_canal')
    end

    it 'com o código deste canal e o de outro, vale o deste' do
      servir(pagina(create(:channel_widget).web_widget_script + canal.web_widget_script))

      expect(conferir).to eq('codigo_na_pagina')
    end

    it 'não chama de outro canal o chat de outra plataforma' do
      outra = create(:channel_widget).web_widget_script.gsub('https://app.example.com', 'https://chat.outra.example')
      servir(pagina(outra))

      expect(conferir).to eq('nao_achamos')
    end

    it 'com o token vindo de uma variável, não acusa outro canal: o código pode ser o certo' do
      outro = create(:channel_widget)
      servir(pagina(outro.web_widget_script.gsub("'#{outro.website_token}'", 'config.websiteToken')))

      expect(conferir).to eq('nao_achamos')
    end

    it 'com o Google Tag Manager, só não acha' do
      servir(pagina('<script async src="https://www.googletagmanager.com/gtm.js?id=GTM-ABC123"></script>'))

      expect(conferir).to eq('nao_achamos')
    end

    it 'não conta o código comentado nem o escrito no texto' do
      servir(pagina("<!-- #{canal.web_widget_script} --><pre>#{CGI.escapeHTML(canal.web_widget_script)}</pre>"))

      expect(conferir).to eq('nao_achamos')
    end
  end

  describe 'a página maior que o teto' do
    let(:enchimento) { '<p>oi</p>' * 300 }

    before do
      stub_const("#{described_class}::OPCOES", described_class::OPCOES.merge(max_bytes: 2.kilobytes))
      stub_const("#{described_class}::MAX_BYTES", 2.kilobytes)
    end

    it 'com o código depois do corte, não acha' do
      servir(pagina(enchimento + canal.web_widget_script))

      expect(conferir).to eq('nao_achamos')
    end

    it 'com o código de outro canal antes do corte, não acusa: o certo pode estar depois' do
      servir(pagina(create(:channel_widget).web_widget_script + enchimento + canal.web_widget_script))

      expect(conferir).to eq('nao_achamos')
    end
  end

  describe 'o endereço' do
    it 'sem https, lê com https; e tira usuário, senha e o que vem depois do #' do
      canal.update!(website_url: 'ana:segredo@loja.example.com/inicio#topo')
      servir(pagina(''), url: "#{site}/inicio")

      expect(conferir).to eq('nao_achamos')
      expect(a_request(:get, "#{site}/inicio").with { |pedido| pedido.headers['Authorization'].nil? }).to have_been_made.once
    end

    it 'com acento no domínio, lê pela forma que o DNS entende' do
      canal.update!(website_url: 'https://padaria-são-jorge.example.com')
      allow(Resolv).to receive(:getaddresses).with('xn--padaria-so-jorge-mnb.example.com').and_return([publico])
      servir(pagina(canal.web_widget_script), url: 'https://xn--padaria-so-jorge-mnb.example.com')

      expect(conferir).to eq('codigo_na_pagina')
    end

    it 'que não é endereço, não abre' do
      allow(Resolv).to receive(:getaddresses).and_return([])
      ['loja da ana', 'https://', 'ftp://loja.example.com', 'javascript://loja.example.com'].each do |texto|
        canal.update!(website_url: texto)

        expect(conferir).to eq('nao_abriu')
      end
    end

    it 'fora das portas 80 e 443, não abre' do
      canal.update!(website_url: "#{site}:8443")
      pedido = servir(pagina(canal.web_widget_script), url: "#{site}:8443")

      expect(conferir).to eq('nao_abriu')
      expect(pedido).not_to have_been_requested
    end
  end

  describe 'o site que não abre' do
    it 'fora do ar, que recusa robô, que não existe ou que não é página' do
      [{ status: 503 }, { status: 403 }, { status: 404 },
       { status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' } }].each do |resposta|
        stub_request(:get, site).to_return(resposta)

        expect(conferir).to eq('nao_abriu')
      end
    end

    it 'com a conexão recusada ou o domínio inexistente' do
      stub_request(:get, site).to_raise(Errno::ECONNREFUSED)
      expect(conferir).to eq('nao_abriu')

      allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return([])
      expect(conferir).to eq('nao_abriu')
    end

    it 'com o DNS que não responde: o prazo de parede corta' do
      stub_const("#{described_class}::PRAZO", 0.05)
      allow(Resolv).to receive(:getaddresses).with('loja.example.com') { sleep(5) }
      inicio = segundos_monotonicos

      expect(conferir).to eq('nao_abriu')
      expect(segundos_monotonicos - inicio).to be < 2
    end

    it 'não pede de novo depois de um erro' do
      pedido = stub_request(:get, site).to_timeout

      expect(conferir).to eq('nao_abriu')
      expect(pedido).to have_been_requested.once
    end

    it 'com um redirecionamento que não é de página' do
      stub_request(:get, site).to_return(status: 302, headers: { 'Location' => 'mailto:contato' })

      expect(conferir).to eq('nao_abriu')
    end

    it 'para depois de três redirecionamentos' do
      stub_request(:get, site).to_return(status: 302, headers: { 'Location' => "#{site}/" })

      expect(conferir).to eq('nao_abriu')
      expect(a_request(:get, site)).to have_been_made.times(4)
    end
  end

  describe 'a rede interna' do
    it 'recusa IP interno no endereço' do
      %w[127.0.0.1 10.0.0.5 192.168.0.10 169.254.169.254 [::1]].each do |ip|
        canal.update!(website_url: "http://#{ip}")

        # Sem resposta falsa para este endereço: um pedido de verdade faria o WebMock reprovar o teste.
        expect(conferir).to eq('nao_abriu')
      end
    end

    it 'recusa também na instalação que libera a rede privada, no endereço e no redirecionamento' do
      with_modified_env(SAFE_FETCH_ALLOW_PRIVATE_NETWORK: 'true') do
        stub_request(:get, site).to_return(status: 302, headers: { 'Location' => 'http://10.0.0.5/' })
        expect(conferir).to eq('nao_abriu')

        canal.update!(website_url: 'http://169.254.169.254')
        expect(conferir).to eq('nao_abriu')
      end
      expect(a_request(:get, 'http://10.0.0.5/')).not_to have_been_made
    end

    it 'recusa nome que resolve para IP interno' do
      allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return(['10.0.0.5'])
      pedido = servir(pagina(canal.web_widget_script))

      expect(conferir).to eq('nao_abriu')
      expect(pedido).not_to have_been_requested
    end

    it 'recusa redirecionamento para endereço interno' do
      stub_request(:get, site).to_return(status: 302, headers: { 'Location' => 'http://169.254.169.254/latest/meta-data/' })
      interno = servir(pagina(canal.web_widget_script), url: 'http://169.254.169.254/latest/meta-data/')

      expect(conferir).to eq('nao_abriu')
      expect(interno).not_to have_been_requested
    end

    it 'recusa o salto quando o nome passa a resolver para IP interno' do
      allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return([publico], ['10.0.0.5'])
      stub_request(:get, site).to_return(status: 302, headers: { 'Location' => '/inicio' })
      inicio = servir(pagina(canal.web_widget_script), url: "#{site}/inicio")

      expect(conferir).to eq('nao_abriu')
      expect(inicio).not_to have_been_requested
    end

    it 'conecta no IP que conferiu, mesmo que o nome troque de IP em seguida' do
      allow(Resolv).to receive(:getaddresses).with('loja.example.com').and_return([publico], ['10.0.0.5'])
      allow(Net::HTTP).to receive(:start).and_call_original
      servir(pagina(canal.web_widget_script))

      expect(conferir).to eq('codigo_na_pagina')
      expect(Resolv).to have_received(:getaddresses).with('loja.example.com').once
      expect(Net::HTTP).to have_received(:start).with('loja.example.com', 443, hash_including(ipaddr: publico)).once
    end
  end

  it 'o log não leva o endereço, o IP, o token nem a mensagem do erro' do
    canal
    linhas = []
    allow(Rails.logger).to receive(:info) { |linha| linhas << linha.to_s }
    stub_request(:get, site).to_raise(Errno::ECONNREFUSED.new("connect to #{publico}:443"))

    conferir

    expect(linhas).to eq(["[conferencia_do_site] canal=#{canal.id} resultado=nao_abriu motivo=SafeFetch::FetchError"])
  end
end
