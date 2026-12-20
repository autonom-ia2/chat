require 'rails_helper'

# #3967 — o cliente HTTP da Akad. Só WebMock e fixtures com o formato das respostas de homologação e dados fictícios.
RSpec.describe Autonomia::Seguradoras::Akad::Cliente do
  let(:api) { 'https://akad.exemplo.test' }
  let(:empresas_url) { "#{api}/partyAdmin/api/obligee/listTakerByUserLogged" }
  let(:analise_url) { "#{api}/rating/api/enterprise-legal-data/brokerage-firm-taker-analysis" }
  let(:cotacao_url) { "#{api}/quotation/api/quotation" }
  let(:minuta_url) { "#{cotacao_url}/100001/quotation-document" }
  let(:pdf_url) { 'https://exemploakad.blob.core.windows.net/minutas/1/minuta.pdf' }
  let(:cliente) { novo_cliente }

  around do |exemplo|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    begin
      with_modified_env(AKAD_API_URL: api, AKAD_CHAVE_DE_ASSINATURA: 'assinatura-teste', AKAD_CLIENT_ID: 'cliente-teste',
                        AKAD_CLIENT_SECRET: 'segredo-teste') { exemplo.run }
    ensure
      Rails.cache = original
    end
  end

  def novo_cliente(account_id: 7, senha: 'senha-teste')
    described_class.new(usuario: 'corretora-teste', senha: senha, account_id: account_id)
  end

  def fixture(nome)
    file_fixture("akad/#{nome}.json").read
  end

  def stub_login(*bearers, expires_in: 3600)
    respostas = (bearers.presence || ['bearer-teste']).map do |bearer|
      { status: 200, body: { access_token: bearer, expires_in: expires_in }.to_json }
    end
    stub_request(:post, "#{api}/security/connect/token").to_return(*respostas)
  end

  def erro_de
    yield
    nil
  rescue Autonomia::Seguradoras::Akad::Erro => e
    e
  end

  describe 'entrar' do
    it 'guarda o Bearer por conta e por senha', :aggregate_failures do
      login = stub_login('um', 'dois', 'tres')

      expect([cliente.entrar, novo_cliente.entrar]).to eq(%w[um um])
      expect(novo_cliente(senha: 'outra').entrar).to eq('dois')
      expect(novo_cliente(account_id: 8).entrar).to eq('tres')
      expect(login).to have_been_requested.times(3)
    end

    it 'o Bearer guardado não vale sem as chaves da instalação nem em outro endereço', :aggregate_failures do
      login = stub_login('um')
      cliente.entrar
      outra = stub_request(:post, 'https://producao.exemplo.test/security/connect/token')
              .to_return(status: 200, body: { access_token: 'de-la', expires_in: 3600 }.to_json)

      with_modified_env(AKAD_CLIENT_SECRET: '') { expect(erro_de { novo_cliente.entrar }.codigo).to eq('indisponivel') }
      with_modified_env(AKAD_API_URL: 'https://producao.exemplo.test') { expect(novo_cliente.entrar).to eq('de-la') }
      expect(login).to have_been_requested.once
      expect(outra).to have_been_requested.once
    end

    it 'não guarda sem conta nem quando a Akad não diz o prazo' do
      login = stub_login(expires_in: nil)

      2.times { novo_cliente.entrar }
      2.times { novo_cliente(account_id: nil).entrar }

      expect(login).to have_been_requested.times(4)
    end

    it 'Bearer guardado e recusado: entra de novo uma vez e repete a chamada' do
      stub_login('velho', 'novo')
      cliente.entrar
      stub_request(:get, empresas_url).with(headers: { 'Authorization' => 'Bearer velho' }).to_return(status: 401)
      stub_request(:get, empresas_url).with(headers: { 'Authorization' => 'Bearer novo' }).to_return(status: 200, body: fixture('empresas'))

      expect(novo_cliente.empresa('12.345.678/0001-95')['nome']).to eq('CONSTRUTORA EXEMPLO LTDA')
    end

    it 'login aceito e chamada recusada: sem permissão, nunca senha errada, e sem repetir' do
      stub_login
      chamada = stub_request(:get, empresas_url).to_return(status: 403)

      expect(erro_de { cliente.empresa('12345678000195') }.codigo).to eq('sem_permissao')
      expect(chamada).to have_been_requested.once
    end
  end

  describe 'empresa' do
    before { stub_login }

    it 'só a empresa do CNPJ, sem e-mail nem telefone', :aggregate_failures do
      stub_request(:get, empresas_url).to_return(status: 200, body: fixture('empresas'))

      empresa = cliente.empresa('12.345.678/0001-95')

      expect(empresa).to include('nome' => 'CONSTRUTORA EXEMPLO LTDA', 'situacao' => 'APPROVED', 'limite_livre' => 750_000.0,
                                 'contragarantia_assinada' => false)
      expect(empresa.to_json).not_to include('pessoa@exemplo.test', '90000', 'OUTRA EMPRESA')
    end

    it 'nil quando a empresa não está no cadastro' do
      stub_request(:get, empresas_url).to_return(status: 200, body: fixture('empresas'))

      expect(cliente.empresa('00000000000191')).to be_nil
    end

    it 'documento de tamanho errado não chama a Akad', :aggregate_failures do
      erro = erro_de { cliente.empresa('123') }

      expect(erro.codigo).to eq('pedido_invalido')
      expect(erro.campos).to eq(['cnpj'])
    end
  end

  it 'analisar: a situação e o nome dos motivos, sem o texto da Akad', :aggregate_failures do
    stub_login
    pedido = stub_request(:post, analise_url)
             .with(body: { 'takerIdentity' => '12345678000195' }, headers: { 'Content-Type' => 'application/json; charset=UTF-8' })
             .to_return(status: 200, body: fixture('analise_recusada'))

    expect(cliente.analisar('12345678000195')).to eq('nome' => 'CONSTRUTORA EXEMPLO LTDA', 'situacao' => 'DENIED',
                                                     'motivos' => %w[estimatedInvoicing foundationValidation])
    expect(pedido).to have_been_requested.once
  end

  describe 'cotar' do
    before { stub_login }

    it 'pede a versão 2.0 e devolve preço e parcelas, sem comissão nem contato', :aggregate_failures do
      stub_request(:post, cotacao_url)
        .with(body: { 'OperationCode' => 'PROTECTOR_LICITANTE' }, headers: { 'Content-Type' => 'application/json;v=2.0' })
        .to_return(status: 200, body: fixture('cotacao'))

      cotacao, para_emitir = cliente.cotar({ 'OperationCode' => 'PROTECTOR_LICITANTE' })

      expect(cotacao).to include('id' => 100_001, 'preco' => 250.0, 'valor_garantido' => 12_000.0, 'cnpj_da_empresa' => '12345678000195')
      expect(cotacao).to include('situacao' => 7, 'pendente' => false)
      expect(cotacao['parcelas'].last).to eq('vezes' => 2, 'valor' => 125.0, 'total' => 250.0)
      # Quem pede pode ser uma pessoa: o nome e o documento só no `para_emitir`, que vai para a coluna cifrada.
      expect(cotacao.to_json).not_to include('33.33', '44.44', 'omission', '@exemplo.test', para_emitir['segurado']['identity'])
      expect(para_emitir.to_json).not_to include('33.33', 'omission')
    end

    it 'cotação em análise na Akad sai como pendente, e a resposta fora da forma é indisponível', :aggregate_failures do
      base = JSON.parse(fixture('cotacao'))
      stub_request(:post, cotacao_url).to_return({ status: 200, body: base.merge('moderationReasons' => ['limite']).to_json },
                                                 { status: 200, body: base.merge('takerData' => 'texto').to_json },
                                                 { status: 200, body: base.except('totalAmount').to_json })

      expect(cliente.cotar({}).first['pendente']).to be(true)
      expect(cliente.cotar({}).first['empresa']).to be_nil
      expect(erro_de { cliente.cotar({}) }.codigo).to eq('indisponivel')
    end

    it 'a Akad não aceita quem pede, ou não acha o CNPJ: cada um com o seu código', :aggregate_failures do
      stub_request(:post, cotacao_url).to_return({ status: 400, body: fixture('cotacao_segurado_nao_aceito') },
                                                 { status: 400, body: fixture('cotacao_cnpj_nao_encontrado') },
                                                 { status: 400, body: 'texto solto' })

      erros = Array.new(3) { erro_de { cliente.cotar({}) } }

      expect(erros.map(&:codigo)).to eq(%w[segurado_nao_aceito cnpj_nao_encontrado pedido_invalido])
      expect(erros.map(&:campos)).to eq([['Insured'], ['PersonalData.Identity'], []])
      expect(erros.map(&:message).join).not_to include('Receita')
    end

    it 'sem resposta depois do envio: indisponível, e pode ter feito', :aggregate_failures do
      stub_request(:post, cotacao_url).to_raise(Net::ReadTimeout).then.to_return(status: 503)

      erros = Array.new(2) { erro_de { cliente.cotar({}) } }

      expect(erros.map(&:codigo).uniq).to eq(['indisponivel'])
      expect(erros.map(&:pode_ter_feito?)).to eq([true, true])
    end
  end

  describe 'minuta' do
    before { stub_login }

    it 'baixa o PDF do armazenamento da Akad sem levar o login' do
      stub_request(:get, minuta_url).to_return(status: 200, body: fixture('minuta'))
      pdf = stub_request(:get, pdf_url)
            .with { |pedido| !pedido.headers.keys.intersect?(%w[Authorization Ocp-Apim-Subscription-Key]) }
            .to_return(status: 200, body: '%PDF-1.7 teste')

      expect(cliente.minuta(100_001)).to eq('%PDF-1.7 teste'.b)
      expect(pdf).to have_been_requested.once
    end

    it 'endereço de fora, ou arquivo que não é PDF: indisponível', :aggregate_failures do
      fora = JSON.parse(fixture('minuta')).merge('url' => 'https://blob.core.windows.net.exemplo.test/minuta.pdf').to_json
      stub_request(:get, minuta_url).to_return({ status: 200, body: fora }, { status: 200, body: fixture('minuta') })
      stub_request(:get, pdf_url).to_return(status: 200, body: '<html>')

      2.times { expect(erro_de { cliente.minuta(100_001) }.codigo).to eq('indisponivel') }
    end
  end

  describe 'emissão' do
    let(:proposta_url) { "#{api}/quotation/api/proposal" }
    let(:emissao_url) { "#{api}/checkout/api/checkout" }
    let(:certificado) { '0001202600000000001' }
    let(:contato) { { email: 'cliente@exemplo.test', telefone: '(11) 93701 0000' } }
    let(:dados) do
      stub_request(:post, cotacao_url).to_return(status: 200, body: fixture('cotacao'))
      cliente.cotar({}).last
    end

    before { stub_login }

    it 'propor: devolve à Akad os dados da cotação, com o e-mail de quem recebe' do
      pedido = stub_request(:post, proposta_url)
               .with(body: hash_including('Identifier' => dados['identificador'], 'EmailsToNofify' => ['cliente@exemplo.test'], 'operationCode' => 1,
                                          'PersonalData' => hash_including('identity' => '11222333000181', 'secondaryDriverCPF' => nil,
                                                                           'email' => 'cliente@exemplo.test', 'phoneNumber' => '(11) 90000 0000')))
               .to_return(status: 200, body: fixture('cotacao'))

      expect(cliente.propor(dados, **contato))
        .to include('preco' => 250.0, 'situacao' => 7, 'pendente' => false, 'parcelas' => include('vezes' => 2, 'valor' => 125.0, 'total' => 250.0))
      expect(pedido).to have_been_requested.once
    end

    it 'emitir: boleto, nas parcelas pedidas, uma vez só, e devolve o certificado', :aggregate_failures do
      pedido = stub_request(:post, emissao_url)
               .with(headers: { 'Content-Type' => 'application/json;v=2.0' },
                     body: hash_including('quotationCode' => dados['identificador'], 'GeneralConditionsAgreed' => true,
                                          'policyData' => { 'operationCode' => 'PROTECTOR_LICITANTE' },
                                          'paymentOption' => hash_including('paymentMethodId' => 1, 'installmentNumber' => 2)))
               .to_return(status: 200, body: fixture('emissao'))

      expect(cliente.emitir(dados, parcelas: 2, **contato)).to eq(certificado)
      expect(pedido).to have_been_requested.once
      expect { cliente.emitir(dados, parcelas: '2', **contato) }.to raise_error(ArgumentError)
    end

    # #4017: sem e-mail e telefone válidos do segurado, a Akad recusa as duas chamadas. O e-mail é sempre o de quem conversa.
    it 'segurado sem telefone: proposta e emissão levam o contato de quem conversa', :aggregate_failures do
      sem_contato = dados.merge('segurado' => dados['segurado'].merge('email' => '', 'phoneNumber' => ''))
      de_quem_conversa = hash_including('email' => 'cliente@exemplo.test', 'phoneNumber' => '(11) 93701 0000')
      proposta = stub_request(:post, proposta_url).with(body: hash_including('PersonalData' => de_quem_conversa))
                                                  .to_return(status: 200, body: fixture('cotacao'))
      emissao = stub_request(:post, emissao_url).with(body: hash_including('insuredData' => de_quem_conversa))
                                                .to_return(status: 200, body: fixture('emissao'))

      cliente.propor(sem_contato, **contato)
      cliente.emitir(sem_contato, parcelas: 1, **contato)

      expect([proposta, emissao]).to all(have_been_requested.once)
    end

    it 'a recusa vai ao log com o motivo da Akad, sem os dígitos', :aggregate_failures do
      linhas = []
      allow(Rails.logger).to receive(:warn) { |linha| linhas << linha }
      erro = { errors: [{ type: 'invalid_parameter', code: 1, field: 'InsuredData', message: 'Informe o e-mail 11222333000181 válido.' }],
               traceId: 'abc123' }
      stub_request(:post, proposta_url).to_return(status: 400, body: erro.to_json)

      erro_de { cliente.propor(dados, **contato) }

      expect(linhas.sole).to include('recusa chamada=propor status=400 trace=abc123', '1/InsuredData: Informe o e-mail ############## válido.')
      expect(linhas.sole).not_to include('11222333000181')
    end

    it 'a segunda emissão da mesma cotação é recusada como já emitida' do
      stub_request(:post, emissao_url).to_return(status: 400, body: fixture('emissao_repetida'))

      expect(erro_de { cliente.emitir(dados, parcelas: 1, **contato) }.codigo).to eq('ja_emitida')
    end

    # A conexão abriu e a resposta não veio inteira, ou veio sem o certificado: a apólice pode existir. Nada é repetido.
    [Net::ReadTimeout, Net::WriteTimeout, OpenSSL::SSL::SSLError, Zlib::BufError, Errno::ECONNRESET, EOFError, Net::HTTPBadResponse,
     ArgumentError].each do |falha|
      it "#{falha} depois do envio: pode ter emitido, e uma chamada só", :aggregate_failures do
        pedido = stub_request(:post, emissao_url).to_raise(falha)

        erro = erro_de { cliente.emitir(dados, parcelas: 1, **contato) }

        # A causa iria ao Sentry com a linha que a Akad mandou.
        expect(erro).to have_attributes(codigo: 'indisponivel', pode_ter_feito?: true, cause: nil)
        expect(pedido).to have_been_requested.once
      end
    end

    it 'recusa com bytes inválidos no nome do campo: pode ter emitido, e nada estoura' do
      stub_request(:post, emissao_url).to_return(status: 400, body: "{\"errors\":[{\"code\":202,\"field\":\"\xFF\"}]}".b)

      expect(erro_de { cliente.emitir(dados, parcelas: 1, **contato) })
        .to have_attributes(codigo: 'pedido_invalido', pode_ter_feito?: true, campos: [])
    end

    it 'resposta que não prova nada: pode ter emitido' do
      stub_request(:post, emissao_url).to_return({ status: 502 }, { status: 302 }, { status: 200, body: '{}' }, { status: 200, body: '{"cert' },
                                                 { status: 409, body: fixture('cotacao_segurado_nao_aceito') }, { status: 400, body: 'texto' })

      expect(Array.new(6) { erro_de { cliente.emitir(dados, parcelas: 1, **contato) }.pode_ter_feito? }).to eq([true] * 6)
    end

    # A recusa de quem pede a garantia só prova quando vem sozinha.
    it 'erro interno da Akad embrulhado em 400, em qualquer campo: pode ter emitido' do
      interno = { type: 'internal_error', code: 0 }
      stub_request(:post, emissao_url).to_return(*[[interno.merge(field: 'X')], [interno.merge(field: 'PersonalData.Identity')],
                                                   [{ code: 202, field: 'Insured' }, interno.merge(field: 'X')]]
                                                   .map { |erros| { status: 400, body: { errors: erros }.to_json } })

      expect(Array.new(3) { erro_de { cliente.emitir(dados, parcelas: 1, **contato) }.pode_ter_feito? }).to eq([true] * 3)
    end

    it 'a conexão nem abriu: não emitiu' do
      dados
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| allow(http).to receive(:start).and_raise(OpenSSL::SSL::SSLError) }
      end

      erro = erro_de { cliente.emitir(dados, parcelas: 1, **contato) }

      expect([erro.codigo, erro.pode_ter_feito?]).to eq(['indisponivel', false])
    end

    it 'recusa com o motivo: não emitiu, e o código da chamada anterior não vale aqui', :aggregate_failures do
      stub_request(:post, emissao_url).to_return(status: 400, body: fixture('cotacao_segurado_nao_aceito'))
      stub_request(:post, proposta_url).to_return(status: 400, body: fixture('emissao_repetida'))

      expect(erro_de { cliente.emitir(dados, parcelas: 1, **contato) }.pode_ter_feito?).to be(false)
      expect(erro_de { cliente.propor(dados, **contato) }.codigo).to eq('pedido_invalido')
    end

    it 'Bearer guardado e recusado na emissão: não repete, e o próximo pedido entra de novo', :aggregate_failures do
      dados
      pedido = stub_request(:post, emissao_url).to_return(status: 401)

      expect(erro_de { novo_cliente.emitir(dados, parcelas: 1, **contato) }.codigo).to eq('sem_permissao')
      expect(pedido).to have_been_requested.once
      stub_login('novo')
      expect(novo_cliente.entrar).to eq('novo')
    end

    it 'o login falhou antes da emissão: não emitiu', :aggregate_failures do
      dados
      pedido = stub_request(:post, emissao_url)
      stub_request(:post, "#{api}/security/connect/token").to_raise(Net::ReadTimeout)

      expect(erro_de { novo_cliente(account_id: nil).emitir(dados, parcelas: 1, **contato) }.pode_ter_feito?).to be(false)
      expect(pedido).not_to have_been_requested
    end

    it 'pessoa física, ou parte que falta na cotação: recusa sem chamar', :aggregate_failures do
      pedido = stub_request(:post, emissao_url)
      pessoa = dados.merge('segurado' => dados['segurado'].merge('identity' => '000.000.001-91'))

      expect(erro_de { cliente.emitir(pessoa, parcelas: 1, **contato) }.codigo).to eq('pessoa_fisica')
      sem_documento = dados.merge('segurado' => dados['segurado'].merge('identity' => ' '))
      [dados.merge('corretor' => nil), dados.except('operacao'), sem_documento].zip(%w[corretor operacao segurado]).each do |incompleto, parte|
        erro = erro_de { cliente.emitir(incompleto, parcelas: 1, **contato) }
        expect([erro.codigo, erro.campos]).to eq(['pedido_invalido', [parte]])
      end
      expect(pedido).not_to have_been_requested
    end

    it 'sem o certificado não consulta: a lista viria de outros clientes', :aggregate_failures do
      [nil, '', 123].each do |certificado|
        expect { cliente.apolice(certificado) }.to raise_error(ArgumentError)
        expect { cliente.boletos(certificado) }.to raise_error(ArgumentError)
      end
    end

    it 'apolice: só a do certificado, com número e arquivo nulos enquanto a Akad gera', :aggregate_failures do
      gerando = JSON.parse(fixture('apolice')).map { |item| item.merge('policyNumber' => nil, 'url' => '') }.to_json
      stub_request(:get, "#{api}/reports/api/policies/getall").with(query: { 'ByNumber' => certificado })
                                                              .to_return({ status: 200, body: gerando }, { status: 200, body: fixture('apolice') })
      stub_request(:get, "#{api}/reports/api/policies/getall").with(query: { 'ByNumber' => 'outro' }).to_return(status: 200, body: fixture('apolice'))

      expect(cliente.apolice(certificado)).to eq('numero' => nil, 'situacao' => 'Em Vigência', 'arquivo' => nil)
      expect(cliente.apolice(certificado)).to include('numero' => '000002026000000000001', 'arquivo' => a_string_including('/documents/'))
      expect(cliente.apolice('outro')).to be_nil
    end

    it 'boletos: um por parcela, na ordem, com o vencimento só em data' do
      stub_request(:get, "#{api}/reports/api/policies/installments/NoAut").with(query: { 'number' => certificado, 'take' => '12' })
                                                                          .to_return(status: 200, body: fixture('boletos'))

      expect(cliente.boletos(certificado)).to match(
        [a_hash_including('parcela' => 1, 'valor' => 125.0, 'vencimento' => '2030-02-01', 'arquivo' => a_string_ending_with('1.pdf')),
         a_hash_including('parcela' => 2, 'vencimento' => '2030-03-01', 'arquivo' => nil)]
      )
    end

    it 'boletos: a linha de outro certificado fica de fora' do
      de_outro, deste = JSON.parse(fixture('boletos'))
      lista = [de_outro.merge('certificateNumber' => 'outro'), deste.merge('certificateNumber' => certificado)]
      stub_request(:get, "#{api}/reports/api/policies/installments/NoAut").with(query: hash_including('number' => certificado))
                                                                          .to_return(status: 200, body: lista.to_json)

      expect(cliente.boletos(certificado).pluck('parcela')).to eq([1])
    end

    it 'arquivo: baixa o PDF da apólice ou do boleto' do
      stub_request(:get, pdf_url).to_return(status: 200, body: '%PDF-1.7 teste')

      expect(cliente.arquivo(pdf_url)).to eq('%PDF-1.7 teste'.b)
    end
  end

  it 'resposta cortada ou mal codificada: indisponível, e o erro não carrega um pedaço dela', :aggregate_failures do
    stub_login
    ['{"email":"pessoa@exemplo.test"', "{\"nome\":\"\xFF\"}".b].each do |corpo|
      stub_request(:get, empresas_url).to_return(status: 200, body: corpo)

      erro = erro_de { cliente.empresa('12345678000195') }

      expect(erro).to have_attributes(codigo: 'indisponivel', pode_ter_feito?: true, cause: nil)
    end
  end

  it 'arquivo acima do teto: indisponível' do
    stub_login
    stub_const('Autonomia::Seguradoras::Akad::Requisicao::ARQUIVO_MAXIMO', 8)
    stub_request(:get, minuta_url).to_return(status: 200, body: fixture('minuta'))
    stub_request(:get, pdf_url).to_return(status: 200, body: '%PDF-1.7 grande demais')

    expect(erro_de { cliente.minuta(100_001) }.codigo).to eq('indisponivel')
  end

  it 'o log não leva endereço, senha, Bearer nem CNPJ' do
    stub_login
    stub_request(:get, empresas_url).to_return(status: 200, body: fixture('empresas'))
    linhas = []
    allow(Rails.logger).to receive(:info) { |linha| linhas << linha.to_s }

    cliente.empresa('12345678000195')

    expect(linhas.join).to include('chamada=empresas status=200')
    expect(linhas.join).not_to include('akad.exemplo.test', 'senha-teste', 'bearer-teste', '12345678000195')
  end

  it 'do_acesso usa o usuário, a senha e a conta do acesso gravado', :aggregate_failures do
    enable_test_encryption!
    acesso = Autonomia::Agents::AcessoDaSeguradora.new(account_id: 7, seguradora: 'akad', login: 'corretora-teste', senha: 'senha-teste')
    login = stub_login

    expect(described_class.do_acesso(acesso).entrar).to eq('bearer-teste')
    expect(cliente.entrar).to eq('bearer-teste')
    expect(login.with(body: hash_including('username' => 'corretora-teste', 'password' => 'senha-teste'))).to have_been_requested.once
  end

  it 'do_acesso recusa o acesso de outro fornecedor' do
    acesso = instance_double(Autonomia::Agents::AcessoDaSeguradora, seguradora: 'justos')

    expect { described_class.do_acesso(acesso) }.to raise_error(ArgumentError)
  end
end
