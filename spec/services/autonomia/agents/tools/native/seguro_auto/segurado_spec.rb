require 'rails_helper'

# #3273 — o segurado da cotação sai da consulta do CPF na Justos (WebMock com a resposta real anonimizada de
# `spec/fixtures/files/justos/pessoa_cpf.json`). Nome, nascimento e sexo achados vão ao corpo da cotação e nunca ao
# retorno (R4); o que faltou volta só como nome de campo.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Segurado do
  let(:api) { 'https://api.justos.com.br' }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:pessoa_url) { "#{api}/brokers/user/personal-information/12345678909" }
  let(:hoje) { Date.new(2026, 11, 28) }
  let(:cliente) { Autonomia::Seguradoras::Justos::Cliente.new(broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90') }
  let(:achado) { JSON.parse(file_fixture('justos/pessoa_cpf.json').read) }

  around do |exemplo|
    with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_API_URL: nil, JUSTOS_ISS: nil) { exemplo.run }
  end

  before do
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' })
                                 .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
    stub_request(:post, "#{api}/brokers/auth/api-token").to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
  end

  def responder_cpf(corpo = achado, status: 200)
    stub_request(:get, pessoa_url).with(headers: { 'Authorization' => 'Bearer bearer-teste' })
                                  .to_return(status: status, body: corpo.to_json)
  end

  def montar(digitados: {}, cpf: '123.456.789-09', hoje: self.hoje, papel: :segurado, cep: '30110-000')
    described_class.montar(cliente: cliente, cpf: cpf, digitados: digitados, cep: cep, hoje: hoje, papel: papel)
  end

  it 'nome, nascimento e sexo da Justos vão ao corpo e nunca ao retorno' do
    responder_cpf

    insured, idade, falta = montar

    expect(falta).to be_nil
    expect(idade).to eq(41)
    expect(insured).to eq('cpf_cnpj' => '12345678909', 'legal_name' => 'Joana Exemplo', 'social_name' => '',
                          'gender' => 'F', 'birth_date' => '1985-03-15', 'cep' => '30110000')
  end

  it 'nascimento convertido para aaaa-mm-dd' do
    responder_cpf

    expect(montar.first['birth_date']).to eq('1985-03-15')
  end

  it 'CPF com pontos vai só com dígitos no caminho e no corpo' do
    pedido = responder_cpf

    insured, = montar(cpf: ' 123.456.789-09 ')

    expect(pedido).to have_been_requested.once
    expect(insured['cpf_cnpj']).to eq('12345678909')
  end

  it 'CPF sem nascimento: falta só data_nascimento' do
    responder_cpf(achado.except('birthday'))

    insured, idade, falta = montar

    expect([insured, idade]).to eq([nil, nil])
    expect(falta).to have_attributes(codigo: 'dados_do_segurado', faltando: %w[data_nascimento], extra: {})
  end

  it 'a falta não traz nada do que a Justos achou' do
    responder_cpf(achado.except('birthday'))

    falta = montar.last

    expect(falta.texto).not_to include('Joana', 'Exemplo', '12345678909')
    expect(falta.to_h.except(:texto).to_json).not_to include('Joana', 'Exemplo', '12345678909')
  end

  it 'digitado preenche só o que faltou' do
    responder_cpf(achado.except('birthday'))

    insured, idade, falta = montar(digitados: { 'nome' => 'Outro Nome', 'data_nascimento' => '1990-01-02', 'sexo' => 'M' })

    expect(falta).to be_nil
    expect(idade).to eq(36)
    expect(insured).to include('legal_name' => 'Joana Exemplo', 'gender' => 'F', 'birth_date' => '1990-01-02')
  end

  it 'CPF não achado (404): falta nome, data_nascimento e sexo, sem recusa de placa' do
    responder_cpf({ 'message' => 'not found' }, status: 404)

    insured, _, falta = montar

    expect(insured).to be_nil
    expect(falta).to have_attributes(codigo: 'dados_do_segurado', faltando: %w[nome data_nascimento sexo])
  end

  it 'CPF não achado e tudo digitado: monta com o digitado' do
    responder_cpf({ 'message' => 'not found' }, status: 404)

    insured, idade, falta = montar(digitados: { 'nome' => ' Joana Exemplo ', 'data_nascimento' => '2004-12-01', 'sexo' => 'f' })

    expect(falta).to be_nil
    expect(idade).to eq(21)
    expect(insured).to include('legal_name' => 'Joana Exemplo', 'gender' => 'F', 'birth_date' => '2004-12-01')
  end

  it 'data digitada fora do formato, no futuro ou longa demais continua faltando' do
    responder_cpf(achado.except('birthday'))

    expect(montar(digitados: { 'data_nascimento' => '15/03/1985' }).last.faltando).to eq(%w[data_nascimento])
    expect(montar(digitados: { 'data_nascimento' => '2027-01-01' }).last.faltando).to eq(%w[data_nascimento])
    expect(montar(digitados: { 'data_nascimento' => "nasci em 15 de março de 1985 #{'x' * 200}" }).last.faltando)
      .to eq(%w[data_nascimento])
    # Formas reduzidas do ISO 8601 ('--03-15' pegaria o ano do relógio do servidor) e AAAA-MM-DD sem os zeros.
    ['--03-15', '20041201', '2004-336', '2004-1-5', '+2004-12-01', '2004-02-30'].each do |data|
      expect(montar(digitados: { 'data_nascimento' => data }).last.faltando).to eq(%w[data_nascimento])
    end
  end

  it 'hoje nulo é erro de programação e sobe, não vira data faltando' do
    responder_cpf(achado.except('birthday'))

    expect { montar(hoje: nil, digitados: { 'data_nascimento' => '1990-01-02' }) }.to raise_error(ArgumentError)
  end

  it 'a falta separa o que pedir ao cliente do formato do parâmetro' do
    responder_cpf({ 'message' => 'not found' }, status: 404)

    texto = montar.last.texto

    expect(texto).to include('nome completo, data de nascimento, sexo. Peça ao cliente só isso, do jeito que ele quiser dizer')
    expect(texto).to include('`data_nascimento` em AAAA-MM-DD', '`sexo` como M ou F')
  end

  it 'CPF ausente, vazio, só pontuação, sem 11 dígitos ou com verificador errado: falta o cpf, sem chamar a Justos' do
    [nil, '', '...-', '123.456.789', '123.456.789-00', '123.456.789-091'].each do |cpf|
      insured, idade, falta = montar(cpf: cpf)

      expect([insured, idade]).to eq([nil, nil])
      expect(falta).to have_attributes(codigo: 'dados_da_cotacao_auto', faltando: %w[cpf])
    end
    expect(a_request(:post, "#{api}/brokers/auth/api-token")).not_to have_been_made
  end

  it 'condutor não achado: falta com os campos do condutor, nunca os do segurado' do
    responder_cpf({ 'message' => 'not found' }, status: 404)

    insured, _, falta = montar(papel: :condutor_principal, cep: nil)

    expect(insured).to be_nil
    expect(falta).to have_attributes(
      codigo: 'dados_do_segurado',
      faltando: %w[condutor_principal.nome condutor_principal.data_nascimento condutor_principal.sexo]
    )
    expect(falta.texto).to include('do condutor principal', '`condutor_principal.data_nascimento`')
    expect(falta.texto).not_to include('do segurado')
  end

  it 'condutor sem CPF: falta condutor_principal.cpf' do
    expect(montar(cpf: nil, papel: :condutor_principal).last.faltando).to eq(%w[condutor_principal.cpf])
  end

  it 'condutor achado: a pessoa sem cep quando não há cep' do
    responder_cpf

    pessoa, idade, falta = montar(papel: :condutor_principal, cep: nil)

    expect(falta).to be_nil
    expect(idade).to eq(41)
    expect(pessoa).to eq('cpf_cnpj' => '12345678909', 'legal_name' => 'Joana Exemplo', 'social_name' => '',
                         'gender' => 'F', 'birth_date' => '1985-03-15')
  end

  it 'a idade conta o aniversário: um dia antes, um ano a menos' do
    responder_cpf

    expect(montar(hoje: Date.new(2026, 3, 14))[1]).to eq(40)
    expect(montar(hoje: Date.new(2026, 3, 15))[1]).to eq(41)
  end

  it 'outra falha da Justos sobe para a ferramenta tratar' do
    responder_cpf({}, status: 500)

    expect { montar }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('indisponivel') }
  end
end
