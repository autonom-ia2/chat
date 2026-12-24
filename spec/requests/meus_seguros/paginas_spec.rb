require 'rails_helper'

# "Meus seguros" (#4145): o que o segurado vê ao abrir o link, e o que não sai para mais ninguém. Os dados são fictícios.
RSpec.describe 'MeusSeguros::Paginas', type: :request do
  let(:account) { conta_com_carteira(locale: 'pt_BR', name: 'Corretora Exemplo') }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo', phone_number: '+5511900000051') }
  let(:carro) do
    guardar_pdf_na(criar_apolice(marina, tipo: 'auto', seguradora: 'Seguradora Exemplo', numero: 'EX-000777', placa: 'ABC1D23',
                                         dono_documento: '10020030088', segurado_nascimento: '1985-03-14', bem: 'Carro Exemplo ABC1D23'))
  end
  let(:link) { Carteira::LinkDosSeguros.criar!(marina) }
  let(:base) { "/meus-seguros/#{link.publico}" }
  let(:certa) { { tipo: 'nascimento', valor: '1985-03-14' } }

  before do
    carro.update!(coberturas: { 'linhas' => [], 'pagamento' => {}, 'so_dele' => true }, coberturas_do_pdf: carro.pdf.blob_id)
    allow(ViteRuby.instance.manifest).to receive(:resolve_entries) do |*names, **|
      { scripts: names.map { |name| "/vite-test/assets/#{name}-entry.js" }, imports: [], stylesheets: [] }
    end
  end

  def abrir(resposta = nil, segredo: link.segredo)
    post "#{base}/abrir", params: { segredo: segredo, resposta: resposta }.compact, as: :json
    response.parsed_body
  end

  it 'a casca tem a corretora e nada do segurado, nem para o robô da prévia, e não vai para buscador nem cache', :aggregate_failures do
    get base

    expect(response).to have_http_status(:ok)
    pagina = Nokogiri::HTML(response.body)
    expect(pagina.at_css('meta[property="og:title"]')['content']).to eq('Meus seguros')
    expect(pagina.at_css('meta[property="og:description"]')['content']).to eq('Corretora Exemplo')
    ['Marina', '900000051', 'Seguradora Exemplo', 'ABC1D23', link.segredo, link.segredo_digest].each do |dado|
      expect(response.body).not_to include(dado)
    end
    expect(response.headers).to include('Cache-Control' => 'no-store', 'Referrer-Policy' => 'no-referrer')
    expect(response.headers['X-Robots-Tag']).to include('noindex')
  end

  it 'pergunta uma vez por aparelho, mostra os seguros e entrega o PDF', :aggregate_failures do
    expect(abrir).to eq('pergunta' => { 'tipo' => 'nascimento', 'outra' => 'cpf' }, 'pausa' => false)
    expect(response).to have_http_status(:unauthorized)

    corpo = abrir(certa)
    expect(response).to have_http_status(:ok)
    expect(corpo['nome']).to eq('Marina')
    expect(corpo['seguros'].sole).to include('id' => carro.id, 'seguradora' => 'Seguradora Exemplo', 'situacao' => 'vale', 'temPdf' => true,
                                             'termina' => carro.fim_vigencia.iso8601)
    %w[10020030088 1985-03-14 ABC1D23 EX-000777].each { |dado| expect(response.body).not_to include(dado) }
    expect(response.headers['Set-Cookie'].to_s.downcase).to include('httponly', "path=#{base.downcase}")

    # O mesmo aparelho não responde de novo.
    expect(abrir['seguros'].size).to eq(1)
    get "#{base}/pdf/#{carro.id}"
    expect(response.media_type).to eq('application/pdf')
    expect(response.headers['Cache-Control']).to eq('no-store')
  end

  it 'só sai o PDF que a leitura confirmou que é só dele: o endereço direto não entrega o que a tela esconde', :aggregate_failures do
    # A conta confere os PDFs e não tem agente: o link é que libera a leitura.
    allow(Carteira::Coberturas).to receive(:confere?).and_return(true)
    abrir(certa)
    lidas = { 'linhas' => [], 'pagamento' => {} }
    guardar = ->(coberturas, **mais) { Carteira::Coberturas.gravar(carro, coberturas: coberturas, coberturas_do_pdf: carro.pdf.blob_id, **mais) }
    sai = lambda do
      na_tela = abrir['seguros'].sole['temPdf']
      get "#{base}/pdf/#{carro.id}"
      na_tela ? expect(response.media_type).to(eq('application/pdf')) : expect(response).to(redirect_to(base))
      na_tela
    end

    { 'nunca lido' => [nil], 'lendo' => [nil, { coberturas_pedidas_em: Time.current }], 'lido antes' => [{ 'linhas' => [] }],
      'diferente' => [{ **lidas, 'diferente' => { 'caso' => 'outro' } }], 'várias pessoas' => [{ **lidas, 'linhas' => [{ 'nome' => 'Vidros' }] }],
      'ilegível' => [lidas] }.each do |estado, (coberturas, mais)|
      guardar.call(coberturas, **mais.to_h)
      expect(sai.call).to be(false), estado
    end
    guardar.call(nil, coberturas_pedidas_em: nil)
    expect(abrir['seguros'].sole).to include('temPdf' => false, 'lendo' => true)
    guardar.call(nil, coberturas_pedidas_em: Time.current)
    Carteira::Coberturas.desistiu!(carro)
    expect(sai.call).to be(false)

    guardar.call({ **lidas, 'so_dele' => true })
    expect(sai.call).to be(true)
    guardar_pdf_na(criar_apolice(create(:contact, account: account), dono_documento: '40050060007'), conteudo: carro.pdf.download)
    expect(sai.call).to be(false)
  end

  it 'o link encaminhado não mostra nada: outro aparelho cai na pergunta, e o PDF volta para a página', :aggregate_failures do
    abrir(certa)
    cookies.to_hash.each_key { |nome| cookies.delete(nome) }
    reset!

    expect(abrir).not_to have_key('seguros')
    get "#{base}/pdf/#{carro.id}"
    expect(response).to redirect_to(base)
  end

  it 'segredo errado e endereço que não existe respondem igual', :aggregate_failures do
    errado = abrir(certa, segredo: 'outro')
    expect(response).to have_http_status(:not_found)
    post '/meus-seguros/naoexiste/abrir', params: { segredo: 'outro' }, as: :json
    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body).to eq(errado)
  end

  it 'cancelado cai na hora, também no aparelho que já abria, e não oferece link novo', :aggregate_failures do
    abrir(certa)
    link.update!(cancelado_em: Time.current)

    expect(abrir).to eq('linkNovo' => false)
    expect(response).to have_http_status(:gone)
    get "#{base}/pdf/#{carro.id}"
    expect(response).to redirect_to(base)
    post "#{base}/link_novo", params: { segredo: link.segredo }, as: :json
    expect(response).to have_http_status(:gone)
  end

  it 'vencido não mostra nada e dá o código do link novo, sempre o mesmo', :aggregate_failures do
    link.update!(expira_em: 1.minute.ago)
    expect(abrir(certa)).to eq('linkNovo' => true)

    codigos = Array.new(2) do
      post "#{base}/link_novo", params: { segredo: link.segredo }, as: :json
      response.parsed_body['codigo']
    end
    expect(codigos.uniq.sole).to start_with('MS-')
  end

  it 'conta que deixou a carteira não abre mais' do
    link
    sem_a_carteira!(account)
    abrir(certa)
    expect(response).to have_http_status(:not_found)
  end
end
