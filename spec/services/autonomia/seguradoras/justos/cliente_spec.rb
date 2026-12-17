require 'rails_helper'

# #3273 — o cliente HTTP da Justos. Só WebMock e as fixtures anonimizadas de `spec/fixtures/files/justos/` (respostas
# reais com os dados pessoais trocados por fictícios); nenhum exemplo chama a Justos.
RSpec.describe Autonomia::Seguradoras::Justos::Cliente do
  let(:api) { 'https://api.justos.com.br' }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:pdf_url) { 'https://pdf.exemplo.test/cotacao' }
  let(:login_url) { "#{api}/brokers/auth/api-token" }
  let(:placa_url) { "#{api}/brokers/vehicle/plate/ABC1D23" }
  let(:quote_id) { '00000000-0000-4000-8000-000000000001' }
  let(:cliente) { novo_cliente }

  around do |exemplo|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    begin
      with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_PDF_COTACAO_URL: pdf_url, JUSTOS_ISS: nil, JUSTOS_API_URL: nil) do
        exemplo.run
      end
    ensure
      Rails.cache = original
    end
  end

  def novo_cliente(account_id: 7)
    described_class.new(account_id: account_id, broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90')
  end

  def fixture(nome)
    file_fixture("justos/#{nome}.json").read
  end

  def stub_parceiro
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' })
                                 .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
  end

  def stub_entrar(*bearers)
    stub_parceiro
    respostas = (bearers.presence || ['bearer-teste']).map { |bearer| { status: 200, body: { 'token' => bearer }.to_json } }
    stub_request(:post, login_url).to_return(*respostas)
  end

  # `com`: o que mais o pedido precisa trazer (corpo, consulta), além do Bearer.
  def stub_com_bearer(metodo, url, bearer: 'bearer-teste', com: {}, **resposta)
    stub_request(metodo, url).with(headers: { 'Authorization' => "Bearer #{bearer}" }, **com).to_return(**resposta)
  end

  # O `Erro` que o bloco levantou; nil quando não levantou (e o `eq` do exemplo falha).
  def erro_levantado
    yield
    nil
  rescue described_class::Erro => e
    e
  end

  def codigo_do_erro(&)
    erro_levantado(&)&.codigo
  end

  describe 'entrar' do
    it 'pede o token do parceiro com iss e faz login com brokerId e CNPJ só dígitos' do
      parceiro = stub_parceiro
      login = stub_request(:post, login_url)
              .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => '12345678000190' },
                    headers: { 'Content-Type' => 'application/json' })
              .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)

      expect(cliente.entrar).to eq('bearer-teste')
      expect(parceiro).to have_been_requested.once
      expect(login).to have_been_requested.once
    end

    it 'o iss vem de JUSTOS_ISS quando existe' do
      outro = stub_request(:get, token_url).with(query: { 'iss' => 'outro-emissor' })
                                           .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
      stub_request(:post, login_url).to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)

      with_modified_env(JUSTOS_ISS: 'outro-emissor') { cliente.entrar }

      expect(outro).to have_been_requested.once
    end

    it 'guarda o Bearer 50 min por conta; segunda chamada não faz login' do
      login = stub_entrar
      allow(Rails.cache).to receive(:write).and_call_original

      2.times { novo_cliente.entrar }
      expect(login).to have_been_requested.once
      expect(Rails.cache).to have_received(:write)
        .with(a_string_starting_with('autonomia:justos:bearer:v1:7:'), 'bearer-teste', expires_in: 50.minutes).once

      novo_cliente(account_id: 8).entrar
      expect(login).to have_been_requested.twice
      travel(51.minutes) { novo_cliente.entrar }
      expect(login).to have_been_requested.times(3)
    end

    it 'a chave do Bearer guardado não leva o broker_id nem o CNPJ' do
      stub_entrar
      allow(Rails.cache).to receive(:write).and_call_original

      cliente.entrar

      expect(Rails.cache).not_to have_received(:write).with(a_string_including('corretora-teste'), any_args)
      expect(Rails.cache).not_to have_received(:write).with(a_string_including('12345678000190'), any_args)
    end

    it 'sem account_id (conferência) e com cache: false, nunca guarda nem lê o Bearer' do
      login = stub_entrar
      2.times { novo_cliente(account_id: nil).entrar }
      2.times { novo_cliente.entrar(cache: false) }
      expect(login).to have_been_requested.times(4)
    end

    it '401 ou 403 no login: acesso_recusado' do
      stub_parceiro
      [401, 403].each do |status|
        stub_request(:post, login_url).to_return(status: status, body: '')
        expect(codigo_do_erro { novo_cliente.entrar }).to eq('acesso_recusado')
      end
    end

    # #3277: a Justos recusa o token do parceiro com 401 `invalid_partner`. É configuração nossa, não o ID da corretora.
    it '401 invalid_partner no login: indisponivel, nunca acesso_recusado, com log só do código' do
      stub_parceiro
      stub_request(:post, login_url).to_return(status: 401, body: { 'error' => 'invalid_partner' }.to_json)
      allow(Rails.logger).to receive(:warn).and_call_original

      expect(codigo_do_erro { novo_cliente.entrar }).to eq('indisponivel')
      expect(Rails.logger).to have_received(:warn).with('[autonomia][justos] parceiro_recusado erro=invalid_partner')
    end

    # #3277: o endereço do token gravado com `?iss=hub2you` virava `iss` duplicado, e a Justos recusava o login. Confere
    # a query que sai do Net::HTTP, antes do WebMock (que normaliza a chave repetida e esconderia a duplicata).
    it 'endereço do token que já traz o iss: vai um iss só, e entra' do
      login = stub_entrar
      allow(Net::HTTP::Get).to receive(:new).and_call_original

      with_modified_env(JUSTOS_TOKEN_URL: "#{token_url}?iss=hub2you") { novo_cliente.entrar(cache: false) }

      expect(Net::HTTP::Get).to have_received(:new).with(having_attributes(query: 'iss=hub2you')).once
      expect(login).to have_been_requested.once
    end

    it 'endereço do token com query malformada: indisponivel, sem chamar' do
      parceiro = stub_request(:get, token_url).with(query: hash_including({}))

      erro = with_modified_env(JUSTOS_TOKEN_URL: "#{token_url}?iss=%zz") { codigo_do_erro { novo_cliente.entrar } }

      expect(erro).to eq('indisponivel')
      expect(parceiro).not_to have_been_requested
    end

    it 'com_consulta troca o parâmetro que a variável já traz e mantém os outros' do
      uri = URI.parse('https://parceiro.exemplo.test/token?iss=outro&versao=2')

      expect(Autonomia::Seguradoras::Justos::Requisicao.com_consulta(uri, iss: 'hub2you').query).to eq('versao=2&iss=hub2you')
      expect(Autonomia::Seguradoras::Justos::Requisicao.com_consulta(URI.parse(pdf_url), id: quote_id).query)
        .to eq("id=#{quote_id}")
    end

    it 'recusa do serviço do parceiro é configuração nossa: indisponivel, sem login' do
      stub_request(:get, token_url).with(query: hash_including({})).to_return(status: 401, body: '')
      login = stub_request(:post, login_url)

      expect(codigo_do_erro { cliente.entrar }).to eq('indisponivel')
      expect(login).not_to have_been_requested
    end

    it 'login sem token na resposta: indisponivel' do
      stub_parceiro
      stub_request(:post, login_url).to_return(status: 200, body: '{}')
      expect(codigo_do_erro { cliente.entrar }).to eq('indisponivel')
    end

    it 'conferência cabe no prazo da tela: token + login até 11 s, sem repetição' do
      conexoes = []
      allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| original.call(*args).tap { |http| conexoes << http } })
      stub_entrar

      novo_cliente(account_id: nil).entrar(cache: false)

      expect(conexoes.sum { |http| http.open_timeout + http.read_timeout }).to be <= 11
      expect(conexoes.map(&:max_retries)).to eq([0, 0])
    end
  end

  describe '401 com o Bearer guardado' do
    before do
      stub_entrar('bearer-velho', 'bearer-novo')
      novo_cliente.entrar
    end

    it 'entra de novo uma vez e repete a chamada' do
      velho = stub_com_bearer(:get, placa_url, bearer: 'bearer-velho', status: 401, body: '')
      novo = stub_com_bearer(:get, placa_url, bearer: 'bearer-novo', status: 200, body: fixture('veiculo_placa'))

      expect(cliente.veiculo_por_placa('ABC1D23')['brand']).to eq('Nissan')
      expect(velho).to have_been_requested.once
      expect(novo).to have_been_requested.once
      expect(a_request(:post, login_url)).to have_been_made.twice

      novo_cliente.veiculo_por_placa('ABC1D23')
      expect(a_request(:post, login_url)).to have_been_made.twice
    end

    it '401 de novo: acesso_recusado, sem laço' do
      stub_request(:get, placa_url).to_return(status: 401, body: '')

      expect(codigo_do_erro { cliente.veiculo_por_placa('ABC1D23') }).to eq('acesso_recusado')
      expect(a_request(:get, placa_url)).to have_been_made.twice
      expect(a_request(:post, login_url)).to have_been_made.twice
    end
  end

  it '401 com Bearer novo (não guardado): acesso_recusado sem entrar de novo' do
    stub_entrar
    stub_request(:get, placa_url).to_return(status: 401, body: '')

    expect(codigo_do_erro { novo_cliente(account_id: nil).veiculo_por_placa('ABC1D23') }).to eq('acesso_recusado')
    expect(a_request(:post, login_url)).to have_been_made.once
    expect(a_request(:get, placa_url)).to have_been_made.once
  end

  describe '.do_acesso' do
    before { enable_test_encryption! }

    it 'lê broker_id do login e CNPJ da senha do acesso, e guarda o Bearer pela conta do acesso' do
      acesso = Autonomia::Agents::AcessoDaSeguradora.new(account_id: 31, seguradora: 'justos', login: 'corretora-teste',
                                                         senha: '12345678000190')
      stub_parceiro
      login = stub_request(:post, login_url)
              .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => '12345678000190' })
              .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
      allow(Rails.cache).to receive(:write).and_call_original

      described_class.do_acesso(acesso).entrar

      expect(login).to have_been_requested.once
      expect(Rails.cache).to have_received(:write).with(a_string_starting_with('autonomia:justos:bearer:v1:31:'), any_args)
    end

    it 'acesso de outro fornecedor levanta, sem chamar' do
      acesso = Autonomia::Agents::AcessoDaSeguradora.new(account_id: 31, seguradora: 'universal', login: 'l', senha: 's')
      expect { described_class.do_acesso(acesso) }.to raise_error(ArgumentError)
    end
  end

  describe 'veículo' do
    before { stub_entrar }

    it 'veiculo_por_placa devolve só os campos do slice, com placa e chassi à parte em identificadores (T13 correção 1)' do
      stub_com_bearer(:get, placa_url, status: 200, body: fixture('veiculo_placa'))

      expect(cliente.veiculo_por_placa('ABC1D23')).to eq(
        'manufacturing_year' => 2012, 'model_year' => 2013, 'brand' => 'Nissan',
        'model' => 'Nissan - MARCH S 1.6 16V Flex Fuel 5p',
        'fipes_info' => [{ 'fipe_code' => '023108-8', 'description' => 'Nissan - MARCH S 1.6 16V Flex Fuel 5p',
                           'fipe_price' => 33_198 }],
        'identificadores' => { 'placa' => 'ABC1D23', 'chassi' => '9BWZZZ377VT004251' }
      )
    end

    it 'veiculo_por_chassi consulta pelo chassi, com o mesmo slice' do
      stub = stub_com_bearer(:get, "#{api}/brokers/vehicle/chassis/9BWZZZ377VT004251", status: 200, body: fixture('veiculo_placa'))

      expect(cliente.veiculo_por_chassi('9BWZZZ377VT004251').keys)
        .to eq(%w[manufacturing_year model_year brand model fipes_info identificadores])
      expect(stub).to have_been_requested.once
    end

    it '404 na consulta do veículo: nao_encontrado' do
      stub_request(:get, placa_url).to_return(status: 404, body: '{"message":"not found"}')
      expect(codigo_do_erro { cliente.veiculo_por_placa('ABC1D23') }).to eq('nao_encontrado')
    end

    it 'placa ou chassi que não é só letra, dígito ou hífen é recusado antes de chamar' do
      ['', nil, 'ABC/1D23', '../x', 'ABC 1D23', 'ÁBC1D23', 'ABC1D23?x=1'].each do |valor|
        expect(codigo_do_erro { cliente.veiculo_por_placa(valor) }).to eq('pedido_invalido')
        expect(codigo_do_erro { cliente.veiculo_por_chassi(valor) }).to eq('pedido_invalido')
      end
      expect(a_request(:get, ->(uri) { uri.path.include?('/brokers/vehicle/') })).not_to have_been_made
    end
  end

  describe 'pessoa' do
    let(:pessoa_url) { "#{api}/brokers/user/personal-information/12345678909" }

    before { stub_entrar }

    it 'converte nascimento dd/mm/aaaa para Date e devolve só nome, nascimento e sexo' do
      stub = stub_com_bearer(:get, pessoa_url, status: 200, body: fixture('pessoa_cpf'))

      expect(cliente.pessoa('123.456.789-09')).to eq('nome' => 'Joana Exemplo', 'nascimento' => Date.new(1985, 3, 15), 'sexo' => 'F')
      expect(stub).to have_been_requested.once
    end

    it 'nascimento ausente ou fora do formato e sexo desconhecido viram nil' do
      stub_com_bearer(:get, pessoa_url, status: 200, body: { 'name' => 'Joana Exemplo', 'birthday' => '1985-03-15', 'sex' => 'X' }.to_json)

      expect(cliente.pessoa('12345678909')).to eq('nome' => 'Joana Exemplo', 'nascimento' => nil, 'sexo' => nil)
    end

    it '404: nao_encontrado' do
      stub_request(:get, pessoa_url).to_return(status: 404, body: '')
      expect(codigo_do_erro { cliente.pessoa('12345678909') }).to eq('nao_encontrado')
    end

    it 'CPF sem dígito: pedido_invalido sem chamar' do
      expect(codigo_do_erro { cliente.pessoa('abc') }).to eq('pedido_invalido')
      expect(a_request(:get, ->(uri) { uri.path.include?('/personal-information/') })).not_to have_been_made
    end
  end

  describe 'seguradoras' do
    before { stub_entrar }

    it 'devolve código e nome, guardada por um dia (a segunda chamada não vai à Justos)' do
      stub = stub_com_bearer(:get, "#{api}/brokers/insurer", status: 200, body: fixture('insurers'))

      lista = cliente.seguradoras
      novo_cliente(account_id: 8).seguradoras

      expect(lista.first).to eq('codigo' => 6467, 'nome' => 'Alfa Seguradora')
      expect(lista.size).to eq(40)
      expect(stub).to have_been_requested.once
    end

    it 'lista vazia conta como falha e não fica guardada' do
      stub_request(:get, "#{api}/brokers/insurer").to_return({ status: 200, body: '[]' }, { status: 200, body: fixture('insurers') })

      expect(codigo_do_erro { cliente.seguradoras }).to eq('indisponivel')
      expect(cliente.seguradoras.size).to eq(40)
    end
  end

  describe 'cotar' do
    let(:pedido) { { 'plate' => 'ABC1D23', 'insured' => { 'cpf_cnpj' => '12345678909' } } }

    before { stub_entrar }

    it 'manda o pedido como JSON e devolve opcoes achatadas sem price nem price_breakdown e plans sem price/annual_price' do
      stub_com_bearer(:post, "#{api}/brokers/quote", com: { body: pedido }, status: 200, body: fixture('cotacao_v2'))

      cotacao = cliente.cotar(pedido)

      expect(cotacao.keys).to eq(%w[quote_id opcoes plans expiration_date])
      expect(cotacao.values_at('quote_id', 'expiration_date')).to eq([quote_id, '2026-12-29T02:59:59.999Z'])
      expect(cotacao['opcoes']['colisao-e-desastres-naturais'].last)
        .to eq('slug' => 'franquia-5', 'coverage_amount' => 0, 'deductible' => 7596.5498046875)
      expect(cotacao['opcoes']['danos-materiais'].map { |opcao| opcao['slug'] })
        .to eq(%w[material-50k material-100k material-150k material-200k material-250k])
      expect(cotacao['plans'].map { |plano| plano['name'] }).to eq(['Roubo e Furto', 'Roubo e Furto + Terceiros', 'Completo'])
      expect(cotacao['plans'].first).to eq('name' => 'Roubo e Furto',
                                           'coverages_selected' => { 'roubo-e-furto' => 'theft-total-loss', 'assistencia-24h' => 'assistencia-24' })
    end

    it 'nada de comissão, preço mensal nem dado pessoal no que volta' do
      stub_com_bearer(:post, "#{api}/brokers/quote", status: 200, body: fixture('cotacao_v2'))

      texto = JSON.generate(cliente.cotar(pedido))

      %w[price price_breakdown annual_price annual_details commission details user].each do |chave|
        expect(texto).not_to include("\"#{chave}\"")
      end
      expect(texto).not_to include('JOANA', 'EXEMPLO', '12345678909', 'broker_commission')
    end

    it 'resposta sem quote_id ou sem coverages_available: indisponivel' do
      stub_request(:post, "#{api}/brokers/quote").to_return({ status: 200, body: { 'coverages_available' => {} }.to_json },
                                                            { status: 200, body: { 'quote_id' => quote_id }.to_json })
      2.times { expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('indisponivel') }
    end

    it '450: veiculo_modificado' do
      stub_request(:post, "#{api}/brokers/quote").to_return(status: 450, body: '{"error":"vehicle_has_modifications"}')
      expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('veiculo_modificado')
    end

    it '400, 404, 409 e 422: pedido_invalido com a mensagem curta da Justos (message ou error, até 200 caracteres) e o status' do
      casos = [[400, { 'message' => 'invalid_birth_date' }, 'invalid_birth_date'],
               [404, { 'error' => 'informe placa ou chassi' }, 'informe placa ou chassi'],
               [409, { 'message' => 'x' * 300 }, 'x' * 200], [422, { 'error' => { 'detalhe' => 'objeto' } }, nil]]
      casos.each do |status, corpo, mensagem|
        stub_request(:post, "#{api}/brokers/quote").to_return(status: status, body: corpo.to_json)
        erro = erro_levantado { cliente.cotar(pedido) }
        expect([erro.codigo, erro.mensagem_da_seguradora, erro.status]).to eq(['pedido_invalido', mensagem, status])
      end
    end

    it '4xx: o campo error vai em erro_da_seguradora, e o context do corpo (chassi, carro) não fica no erro (T14 correção 1)' do
      corpo = { 'error' => 'proposal_already_exists_for_chassis', 'context' => { 'chassi' => '9BWZZZ377VT004251' } }
      stub_request(:post, "#{api}/brokers/quote").to_return(status: 400, body: corpo.to_json)
      erro = erro_levantado { cliente.cotar(pedido) }

      expect(erro.erro_da_seguradora).to eq('proposal_already_exists_for_chassis')
      expect([erro.message, erro.mensagem_da_seguradora, erro.erro_da_seguradora].join(' ')).not_to include('9BWZZZ377VT004251')

      stub_request(:post, "#{api}/brokers/quote").to_return(status: 422, body: { 'error' => { 'detalhe' => 'objeto' } }.to_json)
      expect(erro_levantado { cliente.cotar(pedido) }.erro_da_seguradora).to be_nil
    end

    it 'queda de conexão, timeout e 500: indisponivel' do
      [Errno::ECONNRESET, Errno::EPIPE, Net::ReadTimeout, Net::WriteTimeout, OpenSSL::SSL::SSLError, Zlib::BufError].each do |falha|
        stub_request(:post, "#{api}/brokers/quote").to_raise(falha)
        expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('indisponivel')
      end
      stub_request(:post, "#{api}/brokers/quote").to_timeout
      expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('indisponivel')
      stub_request(:post, "#{api}/brokers/quote").to_return(status: 500, body: 'erro')
      expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('indisponivel')
    end

    it 'JSON inválido em 200: indisponivel' do
      stub_request(:post, "#{api}/brokers/quote").to_return(status: 200, body: '<html>')
      expect(codigo_do_erro { cliente.cotar(pedido) }).to eq('indisponivel')
    end

    it 'prazo de leitura de 20 s e abertura de 2 s, sem repetição' do
      conexoes = []
      allow(Net::HTTP).to(receive(:new).and_wrap_original { |original, *args| original.call(*args).tap { |http| conexoes << http } })
      stub_com_bearer(:post, "#{api}/brokers/quote", status: 200, body: fixture('cotacao_v2'))

      cliente.cotar(pedido)

      expect(conexoes.last.then { |http| [http.open_timeout, http.read_timeout, http.max_retries] }).to eq([2, 20, 0])
    end
  end

  describe 'precificar' do
    let(:selecao) { { 'roubo-e-furto' => 'theft-total-loss', 'assistencia-24h' => 'assistencia-24' } }

    before { stub_entrar }

    it 'pede o preço da seleção e devolve só o anual fatiado (sem commission_amount nem premium_amount)' do
      stub_com_bearer(:post, "#{api}/brokers/quote/#{quote_id}/pricing",
                      com: { body: { 'coverages_selected' => selecao } }, status: 200, body: fixture('pricing_completo'))

      preco = cliente.precificar(quote_id, selecao)

      expect(preco.keys).to eq(%w[total installments])
      expect(preco['total']).to eq(3454.08)
      expect(preco['installments'].first).to eq('months' => 1, 'amount' => 3118.92, 'total_amount' => 3118.92)
      expect(preco['installments'].last).to eq('months' => 10, 'amount' => 345.408, 'total_amount' => 3454.08)
      expect(JSON.generate(preco)).not_to include('commission_amount', 'premium_amount', 'discount', 'monthly')
    end

    it 'resposta sem annual: indisponivel' do
      stub_request(:post, "#{api}/brokers/quote/#{quote_id}/pricing").to_return(status: 200, body: { 'monthly' => {} }.to_json)
      expect(codigo_do_erro { cliente.precificar(quote_id, selecao) }).to eq('indisponivel')
    end

    # #3273 T12 correção 1 (R-P22): o preço em paralelo só usa o Bearer de quem entrou; nada de cache nem login de novo.
    it 'reentrar: false com o Bearer guardado: 401 sobe como acesso_recusado, sem apagar o guardado nem entrar de novo' do
      novo_cliente.entrar
      cliente.entrar
      stub_request(:post, "#{api}/brokers/quote/#{quote_id}/pricing").to_return(status: 401, body: '')

      expect(codigo_do_erro { cliente.precificar(quote_id, selecao, reentrar: false) }).to eq('acesso_recusado')
      expect(a_request(:post, login_url)).to have_been_made.once
      novo_cliente.entrar
      expect(a_request(:post, login_url)).to have_been_made.once
    end

    it 'reentrar: false sem ter entrado antes: erro de programação, sem chamar' do
      expect { cliente.precificar(quote_id, selecao, reentrar: false) }.to raise_error(ArgumentError)
      expect(a_request(:post, "#{api}/brokers/quote/#{quote_id}/pricing")).not_to have_been_made
    end
  end

  describe 'gravar_anual' do
    let(:selecao) { { 'roubo-e-furto' => 'theft-total-loss' } }
    let(:coverages_url) { "#{api}/brokers/quote/#{quote_id}/coverages" }

    before { stub_entrar }

    it 'manda policy_type annual com a seleção e confere o anual na resposta' do
      stub = stub_com_bearer(:put, coverages_url, com: { body: { 'coverages_selected' => selecao, 'policy_type' => 'annual' } },
                                                  status: 200, body: fixture('put_coverages_annual'))

      expect(cliente.gravar_anual(quote_id, selecao)).to be(true)
      expect(stub).to have_been_requested.once
    end

    it 'resposta sem annual: indisponivel' do
      mensal = JSON.parse(fixture('put_coverages_annual')).merge('policy_type' => 'monthly')
      stub_request(:put, coverages_url).to_return({ status: 200, body: mensal.to_json }, { status: 200, body: '{}' })

      2.times { expect(codigo_do_erro { cliente.gravar_anual(quote_id, selecao) }).to eq('indisponivel') }
    end

    it 'id da cotação que não cabe no caminho: pedido_invalido sem chamar' do
      expect(codigo_do_erro { cliente.gravar_anual('../quote', selecao) }).to eq('pedido_invalido')
      expect(a_request(:put, ->(uri) { uri.path.include?('/coverages') })).not_to have_been_made
    end
  end

  describe 'pdf_da_cotacao' do
    let(:pdf) { "%PDF-1.7\n#{'conteudo ' * 10}".b }

    before { stub_entrar }

    it 'pede o PDF pelo id da cotação com o Bearer e devolve os bytes' do
      stub = stub_com_bearer(:get, pdf_url, com: { query: { 'id' => quote_id } },
                                            status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' })

      expect(cliente.pdf_da_cotacao(quote_id)).to eq(pdf)
      expect(stub).to have_been_requested.once
    end

    it 'bytes sem %PDF- no início: indisponivel' do
      stub_request(:get, pdf_url).with(query: hash_including({})).to_return(status: 200, body: '{"erro":"sem plano"}')
      expect(codigo_do_erro { cliente.pdf_da_cotacao(quote_id) }).to eq('indisponivel')
    end

    it 'mais de 10 MB: indisponivel' do
      stub_request(:get, pdf_url).with(query: hash_including({})).to_return(status: 200, body: "%PDF-#{'x' * 10.megabytes}")
      expect(codigo_do_erro { cliente.pdf_da_cotacao(quote_id) }).to eq('indisponivel')
    end

    it 'sem plano gravado (500): indisponivel' do
      stub_request(:get, pdf_url).with(query: hash_including({})).to_return(status: 500, body: '')
      expect(codigo_do_erro { cliente.pdf_da_cotacao(quote_id) }).to eq('indisponivel')
    end

    it 'JUSTOS_PDF_COTACAO_URL ausente: indisponivel sem chamar, com log só do nome' do
      saida = StringIO.new
      allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(saida))

      with_modified_env(JUSTOS_PDF_COTACAO_URL: nil) do
        expect(codigo_do_erro { cliente.pdf_da_cotacao(quote_id) }).to eq('indisponivel')
      end

      expect(saida.string).to include('[autonomia][justos] configuracao_ausente nome=JUSTOS_PDF_COTACAO_URL')
      expect(a_request(:get, ->(uri) { uri.host == 'pdf.exemplo.test' })).not_to have_been_made
    end
  end

  describe 'propor' do
    let(:convert_url) { "#{api}/brokers/quote/convert-formal-quote" }
    let(:corpo) do
      { 'quote_uuid' => quote_id, 'email' => 'joana@exemplo.invalid', 'given_phone_number' => '31999990000',
        'policy_type' => 'annual', 'installments' => 10, 'scheduling_date' => nil }
    end

    it 'manda a proposta anual como veio e devolve true no 201' do
      stub_entrar
      stub = stub_com_bearer(:post, convert_url, com: { body: corpo }, status: 201, body: fixture('convert_formal_quote'))

      expect(cliente.propor(corpo)).to be(true)
      expect(stub).to have_been_requested.once
    end

    it 'recusa corpo sem policy_type annual ou sem installments inteiro antes de chamar' do
      [corpo.except('policy_type'), corpo.merge('policy_type' => 'monthly'), corpo.except('installments'),
       corpo.merge('installments' => '10'), corpo.merge('installments' => 10.0)].each do |errado|
        expect { cliente.propor(errado) }.to raise_error(ArgumentError)
      end
      expect(a_request(:any, ->(uri) { uri.host == 'api.justos.com.br' })).not_to have_been_made
      expect(a_request(:get, ->(uri) { uri.host == 'parceiro.exemplo.test' })).not_to have_been_made
    end
  end

  describe 'link_do_app' do
    let(:link_url) { "#{api}/brokers/quote/#{quote_id}/checkout-link" }

    before { stub_entrar }

    it 'devolve o app_download_url' do
      stub_com_bearer(:get, link_url, status: 200, body: fixture('checkout_link'))
      expect(cliente.link_do_app(quote_id)).to eq('https://justos.app.link/exemplo')
    end

    it 'link que não é https: indisponivel' do
      stub_request(:get, link_url).to_return(status: 200, body: { 'app_download_url' => 'http://justos.app.link/x' }.to_json)
      expect(codigo_do_erro { cliente.link_do_app(quote_id) }).to eq('indisponivel')
    end

    it 'antes da proposta (404): pedido_invalido' do
      stub_request(:get, link_url).to_return(status: 404, body: '')
      expect(codigo_do_erro { cliente.link_do_app(quote_id) }).to eq('pedido_invalido')
    end
  end

  it 'variável ausente: indisponivel sem nenhuma chamada' do
    with_modified_env(JUSTOS_TOKEN_URL: nil) do
      expect(codigo_do_erro { cliente.veiculo_por_placa('ABC1D23') }).to eq('indisponivel')
    end
    expect(a_request(:any, ->(uri) { uri.host == 'api.justos.com.br' })).not_to have_been_made
  end

  it 'log não leva URL, CPF, placa, credencial nem Bearer' do
    saida = StringIO.new
    allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(saida))
    stub_entrar
    stub_com_bearer(:get, placa_url, status: 200, body: fixture('veiculo_placa'))
    stub_request(:get, "#{api}/brokers/user/personal-information/12345678909").to_return(status: 404, body: '{"message":"Joana"}')

    cliente.veiculo_por_placa('ABC1D23')
    codigo_do_erro { cliente.pessoa('12345678909') }

    expect(saida.string).to include('chamada=token status=200', 'chamada=login status=200', 'chamada=veiculo status=200',
                                    'chamada=pessoa status=404')
    expect(saida.string).not_to include('ABC1D23', '12345678909', 'bearer-teste', 'jwt-teste', 'corretora-teste', '12345678000190')
    expect(saida.string).not_to include('exemplo.test', 'api.justos.com.br', 'Joana', 'Nissan')
  end
end
