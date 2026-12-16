require 'rails_helper'

RSpec.describe Autonomia::Seguradoras::Universal::Cliente do
  let(:base) { 'https://api-br.universal-assistance.com' }
  let(:cliente) { described_class.new(login: 'corretor.teste', senha: 's3nha-teste') }

  it 'manda Login e Senha nos cabeçalhos' do
    stub = stub_request(:get, "#{base}/v1/Emissor/Setup")
           .with(headers: { 'Login' => 'corretor.teste', 'Senha' => 's3nha-teste', 'Accept' => 'application/json' })
           .to_return(status: 200, body: file_fixture('../universal/setup.json').read)
    cliente.setup
    expect(stub).to have_been_requested
  end

  it '401 vira acesso_recusado' do
    stub_request(:get, "#{base}/v1/Emissor/Setup").to_return(status: 401, body: '')
    expect { cliente.setup }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('acesso_recusado') }
  end

  it '400 vira pedido_invalido com a mensagem curta da seguradora' do
    stub_request(:post, "#{base}/v1/Compras").to_return(status: 400, body: file_fixture('../universal/compras_400.json').read)
    expect { cliente.comprar({}) }.to raise_error(described_class::Erro) { |e|
      expect(e.codigo).to eq('pedido_invalido')
      expect(e.mensagem_da_seguradora).to eq('Valor enviado no cartão é incompatível com a tarifa do produto')
    }
  end

  it '403 vira acesso_recusado' do
    stub_request(:get, "#{base}/v1/Emissor/Setup").to_return(status: 403, body: '')
    expect { cliente.setup }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('acesso_recusado') }
  end

  [404, 409, 422].each do |status|
    it "#{status} vira pedido_invalido" do
      stub_request(:post, "#{base}/v1/Cotacao").to_return(status: status, body: '{"message":"curta"}')
      expect { cliente.cotar({}) }.to raise_error(described_class::Erro) { |e|
        expect(e.codigo).to eq('pedido_invalido')
        expect(e.mensagem_da_seguradora).to eq('curta')
      }
    end
  end

  it '4xx com corpo que não é JSON vira pedido_invalido sem mensagem' do
    stub_request(:post, "#{base}/v1/Cotacao").to_return(status: 400, body: '<html>ruim</html>')
    expect { cliente.cotar({}) }.to raise_error(described_class::Erro) { |e|
      expect(e.codigo).to eq('pedido_invalido')
      expect(e.mensagem_da_seguradora).to be_nil
    }
  end

  it 'queda de conexão vira indisponivel e é registrada sem a mensagem da exceção' do
    saida = StringIO.new
    allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(saida))
    stub_request(:post, "#{base}/v1/Cotacao").to_raise(Errno::ECONNRESET)
    expect { cliente.cotar({}) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
    expect(saida.string).to include('chamada=cotar status=sem_resposta')
  end

  # #3697: a compra que chegou à Universal e ficou sem resposta pode ter criado o carrinho; a que nem abriu a conexão, não.
  # Quem decide é a fase, não o tipo do erro (#3971): por isso a mesma falha aparece nos dois casos. O WebMock levanta
  # dentro do `request`, com a conexão aberta; a falha ao abrir é simulada no `start`.
  describe 'pode_ter_feito?' do
    def erro_da_compra
      cliente.comprar({})
    rescue described_class::Erro => e
      e
    end

    def conexao_nao_abre(falha)
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| allow(http).to receive(:start).and_raise(falha) }
      end
    end

    [Net::ReadTimeout, Net::WriteTimeout, OpenSSL::SSL::SSLError, Errno::ECONNRESET, Errno::EPIPE, Errno::ETIMEDOUT, EOFError,
     Zlib::BufError, Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError].each do |falha|
      it "#{falha} com a conexão aberta: pode ter feito, e uma chamada só", :aggregate_failures do
        compra = stub_request(:post, "#{base}/v1/Compras").to_raise(falha)
        erro = erro_da_compra
        expect([erro.codigo, erro.pode_ter_feito?]).to eq(['indisponivel', true])
        expect(compra).to have_been_requested.once
      end
    end

    it '5xx e 2xx ilegível: pode ter feito' do
      [{ status: 500, body: '' }, { status: 200, body: '<html>' }].each do |resposta|
        stub_request(:post, "#{base}/v1/Compras").to_return(resposta)
        expect([erro_da_compra.codigo, erro_da_compra.pode_ter_feito?]).to eq(['indisponivel', true])
      end
    end

    [Net::OpenTimeout, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ETIMEDOUT, Errno::ECONNRESET, SocketError,
     OpenSSL::SSL::SSLError].each do |falha|
      it "#{falha} ao abrir a conexão: não fez, e nada foi enviado", :aggregate_failures do
        compra = stub_request(:post, "#{base}/v1/Compras")
        conexao_nao_abre(falha)
        erro = erro_da_compra
        expect([erro.codigo, erro.pode_ter_feito?]).to eq(['indisponivel', false])
        expect(compra).not_to have_been_requested
      end
    end

    it 'a recusa da seguradora (400) não é "pode ter feito"' do
      stub_request(:post, "#{base}/v1/Compras").to_return(status: 400, body: file_fixture('../universal/compras_400.json').read)
      expect(erro_da_compra.pode_ter_feito?).to be(false)
    end
  end

  it 'host ou rede inalcançável, conexão que esgota e IO cortado viram indisponivel (nunca 500 na conferência)' do
    [Errno::EHOSTUNREACH, Errno::ENETUNREACH, Errno::ETIMEDOUT, IOError].each do |falha|
      stub_request(:get, "#{base}/v1/Emissor/Setup").to_raise(falha)
      expect { cliente.setup }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
    end
  end

  it 'o emissor é um resumo do login, igual para o mesmo login e sem o login dentro' do
    outro = described_class.new(login: 'outro.corretor.teste', senha: 's3nha-teste')
    expect(cliente.emissor).to eq(described_class.new(login: 'corretor.teste', senha: 'outra').emissor)
    expect(cliente.emissor).not_to eq(outro.emissor)
    expect(cliente.emissor).not_to include('corretor')
  end

  it '500 vira indisponivel' do
    stub_request(:post, "#{base}/v1/Cotacao").to_return(status: 500, body: 'erro')
    expect { cliente.cotar({}) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
  end

  it 'JSON inválido em 200 vira indisponivel' do
    stub_request(:get, "#{base}/v1/Emissor/Setup").to_return(status: 200, body: '<html>')
    expect { cliente.setup }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
  end

  it 'timeout vira indisponivel' do
    stub_request(:post, "#{base}/v1/Cotacao").to_timeout
    expect { cliente.cotar({}) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
  end

  # #3211: o Setup roda dentro da requisição da tela (Rack::Timeout de 15 s): abertura + leitura até 12 s, sem repetir.
  it 'Setup cabe no prazo da tela: abertura + leitura até 12 s e sem repetição do GET' do
    capturado = nil
    allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| capturado = original.call(*args) })
    stub_request(:get, "#{base}/v1/Emissor/Setup").to_return(status: 200, body: file_fixture('../universal/setup.json').read)

    cliente.setup

    expect(capturado.open_timeout + capturado.read_timeout).to be <= 12
    expect(capturado.max_retries).to eq(0)
  end

  it 'timeout no Setup vira indisponivel' do
    stub_request(:get, "#{base}/v1/Emissor/Setup").to_timeout
    expect { cliente.setup }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
  end

  it 'cotar manda o pedido como JSON e devolve o corpo' do
    stub = stub_request(:post, "#{base}/v1/Cotacao")
           .with(body: { 'a' => 1 }.to_json, headers: { 'Content-Type' => 'application/json' })
           .to_return(status: 200, body: file_fixture('../universal/cotacao.json').read)
    expect(cliente.cotar('a' => 1)).to eq(JSON.parse(file_fixture('../universal/cotacao.json').read))
    expect(stub).to have_been_requested
  end

  it 'URL base pela ENV' do
    with_modified_env(UNIVERSAL_API_BASE_URL: 'https://universal.exemplo.test') do
      stub = stub_request(:get, 'https://universal.exemplo.test/v1/destinos').to_return(status: 200, body: '[]')
      cliente.destinos
      expect(stub).to have_been_requested
    end
  end

  # #3246: o pagamento e o voucher pelo carrinho da proposta. Respostas com dados fictícios.
  describe 'status_do_pagamento e url_do_voucher' do
    let(:status_pago) do
      { 'idCarrinhoCompra' => 987_654, 'statusVoucher' => 'Ativo', 'statusPagamento' => 'Pago', 'formaPagamento' => 2,
        'dataPagamento' => '2026-11-26T11:47:40' }
    end

    it 'status do pagamento: GET com o carrinho no caminho, e devolve o corpo' do
      stub = stub_request(:get, "#{base}/v1/StatusPagamento/987654")
             .with(headers: { 'Login' => 'corretor.teste', 'Senha' => 's3nha-teste' })
             .to_return(status: 200, body: status_pago.to_json)
      expect(cliente.status_do_pagamento(987_654)).to eq(status_pago)
      expect(stub).to have_been_requested
    end

    it 'url do voucher: GET pelo carrinho, em português, impressão b' do
      corpo = { 'url' => 'https://voucher.exemplo.test/PrintVoucher/?numeroCarrinho=dGVzdGU=&idioma=portugues' }
      stub = stub_request(:get, "#{base}/v1/Voucher/imprimir/987654")
             .with(query: { 'tipoParametro' => 'idCarrinho', 'tipoImpressao' => 'b', 'idioma' => 'portugues' })
             .to_return(status: 200, body: corpo.to_json)
      expect(cliente.url_do_voucher('987654')).to eq(corpo)
      expect(stub).to have_been_requested
    end

    it 'carrinho que não é inteiro positivo só de dígitos é recusado antes de qualquer chamada' do
      ['', nil, '0', '-5', '12a', '12/../x', '١٢', ' 12', 12.5, 0].each do |carrinho|
        expect { cliente.status_do_pagamento(carrinho) }
          .to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('pedido_invalido') }
        expect { cliente.url_do_voucher(carrinho) }
          .to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('pedido_invalido') }
      end
      expect(a_request(:get, ->(uri) { uri.host == 'api-br.universal-assistance.com' })).not_to have_been_made
    end

    it 'carrinho inexistente (500) vira indisponivel' do
      stub_request(:get, "#{base}/v1/StatusPagamento/987654").to_return(status: 500, body: '')
      expect { cliente.status_do_pagamento(987_654) }
        .to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
    end

    it 'voucher não encontrado (400 com texto puro) vira pedido_invalido sem mensagem' do
      stub_request(:get, "#{base}/v1/Voucher/imprimir/987654").with(query: hash_including({}))
                                                              .to_return(status: 400, body: '"Voucher não encontrado."')
      expect { cliente.url_do_voucher(987_654) }.to raise_error(described_class::Erro) { |e|
        expect(e.codigo).to eq('pedido_invalido')
        expect(e.mensagem_da_seguradora).to be_nil
      }
    end

    it 'leitura de até 15 s, sem repetição do GET' do
      capturado = nil
      allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| capturado = original.call(*args) })
      stub_request(:get, "#{base}/v1/StatusPagamento/987654").to_return(status: 200, body: status_pago.to_json)
      cliente.status_do_pagamento(987_654)
      expect([capturado.read_timeout, capturado.max_retries]).to eq([15, 0])
    end
  end

  # #3263: o cancelamento do carrinho anterior não pago, antes da proposta nova. Respostas com dados fictícios.
  describe 'cancelar' do
    let(:cancelamento) { "#{base}/v1/Cancelamento/987654" }

    it 'PUT com o carrinho no caminho e corpo {}, com o login, e devolve o corpo' do
      corpo = { 'msg' => 'Carrinho cancelado com sucesso!', 'sucesso' => true }
      stub = stub_request(:put, cancelamento)
             .with(body: '{}', headers: { 'Login' => 'corretor.teste', 'Senha' => 's3nha-teste', 'Content-Type' => 'application/json' })
             .to_return(status: 200, body: corpo.to_json)
      expect(cliente.cancelar('987654')).to eq(corpo)
      expect(stub).to have_been_requested.once
    end

    it 'erro da Universal levanta com o código: 400, 401 e 500' do
      { 400 => 'pedido_invalido', 401 => 'acesso_recusado', 500 => 'indisponivel' }.each do |status, codigo|
        stub_request(:put, cancelamento).to_return(status: status, body: '{"message":"curta"}')
        expect { cliente.cancelar(987_654) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq(codigo) }
      end
    end

    it 'timeout vira indisponivel' do
      stub_request(:put, cancelamento).to_timeout
      expect { cliente.cancelar(987_654) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
    end

    it 'carrinho que não é inteiro positivo só de dígitos é recusado antes de qualquer chamada' do
      ['', nil, '0', '-5', '12a', '12/../x'].each do |carrinho|
        expect { cliente.cancelar(carrinho) }.to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('pedido_invalido') }
      end
      expect(a_request(:put, ->(uri) { uri.host == 'api-br.universal-assistance.com' })).not_to have_been_made
    end

    it 'leitura de até 15 s, sem repetição, e log só com o nome da chamada e o status' do
      saida = StringIO.new
      allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(saida))
      capturado = nil
      allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| capturado = original.call(*args) })
      stub_request(:put, cancelamento).to_return(status: 200, body: { 'msg' => 'cancelado', 'sucesso' => true }.to_json)

      cliente.cancelar(987_654)

      expect([capturado.read_timeout, capturado.max_retries]).to eq([15, 0])
      expect(saida.string).to include('chamada=cancelar status=200')
      expect(saida.string).not_to include('corretor.teste', 's3nha-teste', '987654')
    end
  end

  # #3249: o catálogo de coberturas, sem preço, guardado por um dia por emissor e tipo de viagem.
  describe 'beneficios' do
    let(:catalogo) { file_fixture('../universal/beneficios_internacional.json').read }

    around do |exemplo|
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      begin
        exemplo.run
      ensure
        Rails.cache = original
      end
    end

    def stub_beneficios(nacional, status: 200, corpo: catalogo, login: 'corretor.teste')
      stub_request(:get, "#{base}/v1/beneficios")
        .with(query: { 'idioma' => 'portugues', 'tipoTarifa' => '1', 'nacional' => nacional.to_s },
              headers: { 'Login' => login, 'Senha' => 's3nha-teste' })
        .to_return(status: status, body: corpo)
    end

    it 'GET em português, tarifa 1, com o tipo de viagem, e devolve o corpo' do
      stub = stub_beneficios(false)
      expect(cliente.beneficios(nacional: false)).to eq(JSON.parse(catalogo))
      expect(stub).to have_been_requested
    end

    it 'leitura de até 15 s, sem repetição do GET' do
      capturado = nil
      allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| capturado = original.call(*args) })
      stub_beneficios(false)
      cliente.beneficios(nacional: false)
      expect([capturado.read_timeout, capturado.max_retries]).to eq([15, 0])
    end

    it 'a segunda chamada vem do cache, separado por nacional e internacional' do
      internacional = stub_beneficios(false)
      nacional = stub_beneficios(true, corpo: file_fixture('../universal/beneficios_nacional.json').read)
      2.times { cliente.beneficios(nacional: false) }
      2.times { cliente.beneficios(nacional: true) }
      expect(internacional).to have_been_requested.once
      expect(nacional).to have_been_requested.once
    end

    it 'o cache é por emissor, e a chave não leva login nem senha' do
      stub = stub_beneficios(false)
      stub_do_outro = stub_beneficios(false, login: 'outro.corretor.teste')
      outro = described_class.new(login: 'outro.corretor.teste', senha: 's3nha-teste')
      allow(Rails.cache).to receive(:fetch).and_call_original

      [cliente, outro, cliente].each { |quem| quem.beneficios(nacional: false) }

      expect(stub).to have_been_requested.once
      expect(stub_do_outro).to have_been_requested.once
      expect(Rails.cache).to have_received(:fetch).with(a_string_including(cliente.emissor), anything).twice
      expect(Rails.cache).not_to have_received(:fetch).with(a_string_including('corretor.teste'), anything)
      expect(Rails.cache).not_to have_received(:fetch).with(a_string_including('s3nha-teste'), anything)
    end

    it 'a falha levanta e não fica no cache' do
      stub_beneficios(false, status: 500, corpo: '')
      expect { cliente.beneficios(nacional: false) }
        .to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
      stub = stub_beneficios(false)
      expect(cliente.beneficios(nacional: false)).to eq(JSON.parse(catalogo))
      # O padrão do WebMock conta as duas idas (a do 500 e a nova): a segunda não veio do cache.
      expect(stub).to have_been_requested.twice
    end

    it 'catálogo sem plano conta como falha (indisponivel) e não fica no cache' do
      stub_beneficios(false, corpo: { 'beneficios' => [], 'produtos' => [] }.to_json)
      expect { cliente.beneficios(nacional: false) }
        .to raise_error(described_class::Erro) { |e| expect(e.codigo).to eq('indisponivel') }
      stub_beneficios(false)
      expect(cliente.beneficios(nacional: false)).to eq(JSON.parse(catalogo))
    end
  end

  it 'log sem credencial, sem corpo, sem dado pessoal (R2/R5)' do
    saida = StringIO.new
    allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(saida))
    stub_request(:post, "#{base}/v1/Compras").to_return(status: 400, body: file_fixture('../universal/compras_400.json').read)
    begin
      cliente.comprar('DadosTitular' => { 'Documento' => '52998224725', 'Nome' => 'Fulano' })
    rescue described_class::Erro
      nil
    end
    expect(saida.string).to include('chamada=comprar status=400')
    expect(saida.string).not_to include('corretor.teste', 's3nha-teste', '52998224725', 'Fulano', 'incompatível')
  end
end
