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

      cotacao = cliente.cotar({ 'OperationCode' => 'PROTECTOR_LICITANTE' })

      expect(cotacao).to include('id' => 100_001, 'preco' => 250.0, 'valor_garantido' => 12_000.0, 'cnpj_da_empresa' => '12345678000195')
      expect(cotacao).to include('situacao' => 7, 'pendente' => false)
      expect(cotacao['parcelas'].last).to eq('vezes' => 2, 'valor' => 125.0, 'total' => 250.0)
      expect(cotacao.except('para_emitir').to_json).not_to include('33.33', 'omission', '@exemplo.test')
      expect(cotacao['para_emitir'].to_json).not_to include('33.33', 'omission')
    end

    it 'cotação em análise na Akad sai como pendente, e a resposta fora da forma é indisponível', :aggregate_failures do
      base = JSON.parse(fixture('cotacao'))
      stub_request(:post, cotacao_url).to_return({ status: 200, body: base.merge('moderationReasons' => ['limite']).to_json },
                                                 { status: 200, body: base.merge('takerData' => 'texto').to_json },
                                                 { status: 200, body: base.except('totalAmount').to_json })

      expect(cliente.cotar({})['pendente']).to be(true)
      expect(cliente.cotar({})['empresa']).to be_nil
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

    it 'sem resposta depois do envio pode ter feito; sem conexão, não', :aggregate_failures do
      stub_request(:post, cotacao_url).to_raise(Net::ReadTimeout).then.to_raise(Errno::ECONNREFUSED).then.to_return(status: 503)

      erros = Array.new(3) { erro_de { cliente.cotar({}) } }

      expect(erros.map(&:codigo).uniq).to eq(['indisponivel'])
      expect(erros.map(&:pode_ter_feito?)).to eq([true, false, true])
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
    let(:emissao_url) { "#{api}/checkout/api/checkout" }
    let(:certificado) { '0001202600000000001' }
    let(:dados) do
      stub_request(:post, cotacao_url).to_return(status: 200, body: fixture('cotacao'))
      cliente.cotar({})['para_emitir']
    end

    before { stub_login }

    it 'propor: devolve à Akad os dados da cotação, com o e-mail de quem recebe' do
      pedido = stub_request(:post, "#{api}/quotation/api/proposal")
               .with(body: hash_including('Identifier' => dados['identificador'], 'EmailsToNofify' => ['cliente@exemplo.test'], 'operationCode' => 1,
                                          'PersonalData' => hash_including('identity' => '11222333000181', 'secondaryDriverCPF' => nil)))
               .to_return(status: 200, body: fixture('cotacao'))

      expect(cliente.propor(dados, email: 'cliente@exemplo.test')).to be(true)
      expect(pedido).to have_been_requested.once
    end

    it 'emitir: boleto, nas parcelas pedidas, uma vez só, e devolve o certificado', :aggregate_failures do
      pedido = stub_request(:post, emissao_url)
               .with(headers: { 'Content-Type' => 'application/json;v=2.0' },
                     body: hash_including('quotationCode' => dados['identificador'], 'GeneralConditionsAgreed' => true,
                                          'policyData' => { 'operationCode' => 'PROTECTOR_LICITANTE' },
                                          'paymentOption' => hash_including('paymentMethodId' => 1, 'installmentNumber' => 2)))
               .to_return(status: 200, body: fixture('emissao'))

      expect(cliente.emitir(dados, parcelas: 2)).to eq(certificado)
      expect(pedido).to have_been_requested.once
      expect { cliente.emitir(dados, parcelas: '2') }.to raise_error(ArgumentError)
    end

    it 'a segunda emissão da mesma cotação é recusada como já emitida' do
      stub_request(:post, emissao_url).to_return(status: 400, body: fixture('emissao_repetida'))

      expect(erro_de { cliente.emitir(dados, parcelas: 1) }.codigo).to eq('ja_emitida')
    end

    # Sem resposta, resposta cortada e 2xx sem certificado: a apólice pode existir. Nada é repetido aqui.
    it 'sem saber se emitiu: pode ter feito, e uma chamada só por pedido', :aggregate_failures do
      pedido = stub_request(:post, emissao_url).to_raise(Net::ReadTimeout).then.to_return({ status: 502 }, { status: 200, body: '{}' })

      erros = Array.new(3) { erro_de { cliente.emitir(dados, parcelas: 1) } }

      expect(erros.map(&:codigo).uniq).to eq(['indisponivel'])
      expect(erros.map(&:pode_ter_feito?)).to eq([true, true, true])
      expect(pedido).to have_been_requested.times(3)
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

    it 'arquivo: baixa o PDF da apólice ou do boleto' do
      stub_request(:get, pdf_url).to_return(status: 200, body: '%PDF-1.7 teste')

      expect(cliente.arquivo(pdf_url)).to eq('%PDF-1.7 teste'.b)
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
