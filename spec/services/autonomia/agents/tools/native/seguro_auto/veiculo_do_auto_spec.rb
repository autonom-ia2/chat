require 'rails_helper'

# #3273 — o veículo da cotação sai da consulta de placa da Justos (WebMock com a resposta real anonimizada de
# `spec/fixtures/files/justos/veiculo_placa.json`): código FIPE e anos nunca vêm do modelo (R3), e as barreiras do
# perfil (FIPE acima de R$ 250 mil, mais de 20 anos) ficam no servidor.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::VeiculoDoAuto do
  let(:api) { 'https://api.justos.com.br' }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:placa_url) { "#{api}/brokers/vehicle/plate/ABC1D23" }
  let(:hoje) { Date.new(2026, 11, 28) }
  let(:cliente) { Autonomia::Seguradoras::Justos::Cliente.new(broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90') }
  let(:consulta) { JSON.parse(file_fixture('justos/veiculo_placa.json').read) }
  let(:duas_versoes) do
    [{ 'fipe_code' => '002111-0', 'description' => 'Corolla XEi 2.0', 'fipe_price' => 120_000 },
     { 'fipe_code' => '002222-0', 'description' => 'Corolla Altis 2.0', 'fipe_price' => 140_000 }]
  end

  around do |exemplo|
    with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_API_URL: nil, JUSTOS_ISS: nil) { exemplo.run }
  end

  before do
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' })
                                 .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
    stub_request(:post, "#{api}/brokers/auth/api-token").to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
  end

  def responder_placa(corpo = consulta, status: 200)
    stub_request(:get, placa_url).with(headers: { 'Authorization' => 'Bearer bearer-teste' })
                                 .to_return(status: status, body: corpo.to_json)
  end

  def resolver(placa: 'ABC1D23', chassi: nil, versao_fipe: nil, zero_km: nil)
    described_class.resolver(cliente: cliente, placa: placa, chassi: chassi, versao_fipe: versao_fipe, zero_km: zero_km,
                             hoje: hoje)
  end

  it 'uma versão: segue com fipe_code da consulta' do
    responder_placa

    veiculo, falta = resolver(versao_fipe: 7)

    expect(falta).to be_nil
    expect(veiculo).to eq('marca' => 'Nissan', 'modelo' => 'Nissan - MARCH S 1.6 16V Flex Fuel 5p', 'ano_modelo' => 2013,
                          'ano_fabricacao' => 2012, 'fipe_code' => '023108-8', 'fipe_preco' => 33_198, 'zero_km' => false,
                          'origem' => 'placa', 'versoes' => 1)
  end

  it 'o veículo devolvido não tem placa nem chassi' do
    responder_placa

    veiculo, = resolver

    expect(veiculo.values.map(&:to_s)).not_to include('ABC1D23', '9BWZZZ377VT004251')
  end

  it 'placa e chassi da consulta vêm à parte, no terceiro item, só letras e dígitos (T13 correção 1)' do
    responder_placa(consulta.merge('plate' => 'abc-1d23', 'chassi' => nil))

    _veiculo, falta, identificadores = resolver

    expect(falta).to be_nil
    expect(identificadores).to eq('placa' => 'ABC1D23', 'chassi' => nil)
  end

  it 'placa e chassi da consulta fora da forma ficam nil: um identificador genérico não casa com outro carro' do
    responder_placa(consulta.merge('plate' => '0000000', 'chassi' => 'SEM CHASSI'))

    _veiculo, falta, identificadores = resolver

    expect(falta).to be_nil
    expect(identificadores).to eq('placa' => nil, 'chassi' => nil)
  end

  it 'chassi da consulta na forma de chassi segue, só letras e dígitos' do
    responder_placa(consulta.merge('plate' => nil, 'chassi' => '9bw zzz377vt004251'))

    _veiculo, _falta, identificadores = resolver

    expect(identificadores).to eq('placa' => nil, 'chassi' => '9BWZZZ377VT004251')
  end

  it 'placa com hífen, espaço e minúscula: consulta só letras e dígitos' do
    pedido = responder_placa

    resolver(placa: ' abc-1d23 ')

    expect(pedido).to have_been_requested.once
  end

  it 'sem placa: consulta pelo chassi' do
    chassi = stub_request(:get, "#{api}/brokers/vehicle/chassis/9BWZZZ377VT004251")
             .to_return(status: 200, body: consulta.to_json)

    veiculo, = resolver(placa: nil, chassi: '9bwzzz377vt004251')

    expect(chassi).to have_been_requested.once
    expect(veiculo).to include('fipe_code' => '023108-8', 'origem' => 'chassi')
  end

  it 'sem placa e sem chassi: recusa dados_da_cotacao_auto sem consultar' do
    veiculo, falta = resolver(placa: '', chassi: nil)

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'dados_da_cotacao_auto', faltando: %w[placa])
    expect(a_request(:post, "#{api}/brokers/auth/api-token")).not_to have_been_made
  end

  it 'duas versões sem índice: recusa versao_fipe com a lista' do
    responder_placa(consulta.merge('fipes_info' => duas_versoes))

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(
      codigo: 'versao_fipe', faltando: %w[versao_fipe],
      extra: { 'versoes' => [{ 'indice' => 1, 'descricao' => 'Corolla XEi 2.0' }, { 'indice' => 2, 'descricao' => 'Corolla Altis 2.0' }] }
    )
    expect(falta.texto).not_to include('002111-0', '002222-0')
  end

  it 'índice 2: usa o fipe_code da 2ª' do
    responder_placa(consulta.merge('fipes_info' => duas_versoes))

    veiculo, falta = resolver(versao_fipe: 2)

    expect(falta).to be_nil
    expect(veiculo).to include('fipe_code' => '002222-0', 'fipe_preco' => 140_000, 'modelo' => 'Corolla Altis 2.0')
  end

  it 'índice em texto ("1") também vale' do
    responder_placa(consulta.merge('fipes_info' => duas_versoes))

    veiculo, = resolver(versao_fipe: '1')

    expect(veiculo['fipe_code']).to eq('002111-0')
  end

  it 'índice fora da lista: pergunta a versão de novo' do
    responder_placa(consulta.merge('fipes_info' => duas_versoes))

    _, falta = resolver(versao_fipe: 3)

    expect(falta.codigo).to eq('versao_fipe')
  end

  it 'FIPE 260 mil: fora_do_perfil sem cotar' do
    versao = consulta['fipes_info'].first.merge('fipe_price' => 260_000)
    responder_placa(consulta.merge('fipes_info' => [versao]))

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'fora_do_perfil', extra: { 'motivo' => 'fipe' }, faltando: [])
    expect(a_request(:post, "#{api}/brokers/quote")).not_to have_been_made
  end

  it 'FIPE de exatamente 250 mil ainda entra' do
    versao = consulta['fipes_info'].first.merge('fipe_price' => 250_000)
    responder_placa(consulta.merge('fipes_info' => [versao]))

    veiculo, falta = resolver

    expect(falta).to be_nil
    expect(veiculo['fipe_preco']).to eq(250_000)
  end

  it 'todas as versões acima do teto: fora_do_perfil sem perguntar a versão' do
    caras = duas_versoes.map { |versao| versao.merge('fipe_price' => 300_000) }
    responder_placa(consulta.merge('fipes_info' => caras))

    _, falta = resolver

    expect(falta).to have_attributes(codigo: 'fora_do_perfil', extra: { 'motivo' => 'fipe' })
  end

  it 'a versão escolhida acima do teto: fora_do_perfil' do
    versoes = [duas_versoes.first, duas_versoes.last.merge('fipe_price' => 251_000)]
    responder_placa(consulta.merge('fipes_info' => versoes))

    _, falta = resolver(versao_fipe: 2)

    expect(falta).to have_attributes(codigo: 'fora_do_perfil', extra: { 'motivo' => 'fipe' })
  end

  it 'fabricação há 21 anos: fora_do_perfil' do
    responder_placa(consulta.merge('manufacturing_year' => hoje.year - 21, 'model_year' => hoje.year - 20))

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'fora_do_perfil', extra: { 'motivo' => 'idade' })
  end

  it 'fabricação há 20 anos: ainda entra' do
    responder_placa(consulta.merge('manufacturing_year' => hoje.year - 20, 'model_year' => hoje.year - 20))

    _, falta = resolver

    expect(falta).to be_nil
  end

  it 'ano atual sem zero_km: pergunta' do
    responder_placa(consulta.merge('manufacturing_year' => hoje.year, 'model_year' => hoje.year + 1))

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'zero_km', faltando: %w[zero_km])
  end

  it 'ano atual com a resposta do cliente: segue com o 0 km dito' do
    responder_placa(consulta.merge('manufacturing_year' => hoje.year, 'model_year' => hoje.year))

    expect(resolver(zero_km: true).first['zero_km']).to be(true)
    expect(resolver(zero_km: 'false').first['zero_km']).to be(false)
  end

  it 'carro de ano anterior nunca é 0 km, mesmo com zero_km true' do
    responder_placa

    expect(resolver(zero_km: true).first['zero_km']).to be(false)
  end

  it 'placa não achada: veiculo_nao_encontrado' do
    responder_placa({ 'message' => 'not found' }, status: 404)

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'veiculo_nao_encontrado', faltando: %w[placa])
  end

  it 'consulta sem versão FIPE: veiculo_sem_fipe, que manda passar para a equipe' do
    responder_placa(consulta.merge('fipes_info' => []))

    _, falta = resolver

    expect(falta).to have_attributes(codigo: 'veiculo_sem_fipe', faltando: [])
    expect(falta.texto).to include('Passe a conversa para a equipe')
  end

  it 'consulta sem model_year: passa para a equipe, sem cotar' do
    [consulta.except('model_year'), consulta.merge('model_year' => ''), consulta.merge('model_year' => 0),
     consulta.except('model_year', 'manufacturing_year')].each do |corpo|
      responder_placa(corpo)

      veiculo, falta = resolver(zero_km: false)

      expect(veiculo).to be_nil
      expect(falta).to have_attributes(codigo: 'veiculo_sem_fipe', faltando: [])
      expect(falta.texto).to include('sem o ano do modelo', 'Passe a conversa para a equipe')
    end
  end

  it 'sem model_year mas fabricado há 21 anos: fora_do_perfil vem antes' do
    responder_placa(consulta.except('model_year').merge('manufacturing_year' => hoje.year - 21))

    expect(resolver.last).to have_attributes(codigo: 'fora_do_perfil', extra: { 'motivo' => 'idade' })
  end

  it 'versão sem fipe_price não passa a barreira' do
    caras = [{ 'fipe_code' => '009999-0', 'description' => 'Importado V8', 'fipe_price' => nil },
             { 'fipe_code' => '009998-0', 'description' => 'Importado V12', 'fipe_price' => 'consulte' }]
    responder_placa(consulta.merge('fipes_info' => caras))

    veiculo, falta = resolver(versao_fipe: 1)

    expect(veiculo).to be_nil
    expect(falta.codigo).to eq('veiculo_sem_fipe')
  end

  it 'versão sem preço sai da lista e não muda o número das outras' do
    sem_preco = { 'fipe_code' => '009999-0', 'description' => 'Sem preço', 'fipe_price' => nil }
    responder_placa(consulta.merge('fipes_info' => [sem_preco, *duas_versoes]))

    _, falta = resolver
    veiculo, = resolver(versao_fipe: 2)

    expect(falta.extra['versoes'].pluck('descricao')).to eq(['Corolla XEi 2.0', 'Corolla Altis 2.0'])
    expect(veiculo['fipe_code']).to eq('002222-0')
  end

  it 'placa não achada com o chassi na chamada: consulta o chassi antes de pedir de novo' do
    responder_placa({ 'message' => 'not found' }, status: 404)
    chassi = stub_request(:get, "#{api}/brokers/vehicle/chassis/9BWZZZ377VT004251")
             .to_return(status: 200, body: consulta.to_json)

    veiculo, falta = resolver(chassi: '9BWZZZ377VT004251')

    expect(chassi).to have_been_requested.once
    expect(falta).to be_nil
    expect(veiculo).to include('fipe_code' => '023108-8', 'origem' => 'chassi')
  end

  it 'placa e chassi não achados: veiculo_nao_encontrado pedindo para conferir os dois' do
    responder_placa({ 'message' => 'not found' }, status: 404)
    stub_request(:get, "#{api}/brokers/vehicle/chassis/9BWZZZ377VT004251").to_return(status: 404, body: '{}')

    _, falta = resolver(chassi: '9BWZZZ377VT004251')

    expect(falta).to have_attributes(codigo: 'veiculo_nao_encontrado', faltando: %w[placa chassi])
  end

  it 'chassi não achado (sem placa): veiculo_nao_encontrado pedindo o chassi' do
    stub_request(:get, "#{api}/brokers/vehicle/chassis/9BWZZZ377VT004251").to_return(status: 404, body: '{}')

    _, falta = resolver(placa: nil, chassi: '9BWZZZ377VT004251')

    expect(falta).to have_attributes(codigo: 'veiculo_nao_encontrado', faltando: %w[chassi],
                                     texto: described_class::TEXTOS[:chassi_nao_encontrado])
  end

  it '4xx da Justos na consulta (o dado recusado): veiculo_nao_encontrado, como o 404 (T12 correção 2)' do
    responder_placa({ 'message' => 'placa inválida' }, status: 422)

    veiculo, falta = resolver

    expect(veiculo).to be_nil
    expect(falta).to have_attributes(codigo: 'veiculo_nao_encontrado', faltando: %w[placa])
  end

  it 'outra falha da Justos sobe para a ferramenta tratar' do
    responder_placa({}, status: 500)

    expect { resolver }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('indisponivel') }
  end
end
