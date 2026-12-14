require 'rails_helper'

# #3273 — a conferência do acesso da corretora na Justos: um login real (token do parceiro + brokerId e CNPJ), sem
# Bearer guardado. Só WebMock.
RSpec.describe Autonomia::Seguradoras::Justos::Conferencia do
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:login_url) { 'https://api.justos.com.br/brokers/auth/api-token' }
  let(:conferencia) { described_class.new({ 'broker_id' => 'corretora-teste', 'cnpj' => '12.345.678/0001-90' }) }

  around do |exemplo|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    begin
      with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_ISS: nil, JUSTOS_API_URL: nil) { exemplo.run }
    ensure
      Rails.cache = original
    end
  end

  before do
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' })
                                 .to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
  end

  it 'login aceito: ok sem capacidades, com brokerId e CNPJ só dígitos, e nada guardado' do
    login = stub_request(:post, login_url)
            .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => '12345678000190' })
            .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
    allow(Rails.cache).to receive(:write).and_call_original

    expect(conferencia.call).to eq(estado: 'ok', motivo: nil, capacidades: {})
    expect(login).to have_been_requested.once
    expect(Rails.cache).not_to have_received(:write)
  end

  it 'CNPJ com letras (Receita, desde julho de 2026): vai à Justos em maiúsculas, sem pontuação' do
    login = stub_request(:post, login_url)
            .with(body: { 'token' => 'jwt-teste', 'brokerId' => 'corretora-teste', 'cpf_cnpj' => 'AAAAAAAAAAAA11' })
            .to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)

    resultado = described_class.new({ 'broker_id' => 'corretora-teste', 'cnpj' => 'aa.aaa.aaa/aaaa-11' }).call

    expect(resultado).to eq(estado: 'ok', motivo: nil, capacidades: {})
    expect(login).to have_been_requested.once
  end

  it 'confere de novo a cada chamada (nunca usa Bearer guardado)' do
    login = stub_request(:post, login_url).to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)

    2.times { conferencia.call }

    expect(login).to have_been_requested.twice
  end

  # #3277: a recusa do token do parceiro não é o ID nem o CNPJ da corretora: a tela não pode dizer que eles estão errados.
  it '401 invalid_partner no login: não conferido, nunca recusado' do
    stub_request(:post, login_url).to_return(status: 401, body: { 'error' => 'invalid_partner' }.to_json)

    expect(conferencia.call).to eq(estado: Autonomia::Seguradoras::Fornecedores::NAO_CONFERIDO, motivo: 'indisponivel',
                                   capacidades: {})
  end

  it '401 no login: recusado com acesso_recusado' do
    stub_request(:post, login_url).to_return(status: 401, body: '')

    expect(conferencia.call).to eq(estado: 'recusado', motivo: 'acesso_recusado', capacidades: {})
  end

  it 'timeout no login: nao_conferido com indisponivel, sem levantar' do
    stub_request(:post, login_url).to_timeout

    expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'indisponivel', capacidades: {})
  end

  it '400 no login não é recusa de acesso: nao_conferido com pedido_invalido' do
    stub_request(:post, login_url).to_return(status: 400, body: '{"message":"brokerId invalido"}')

    expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'pedido_invalido', capacidades: {})
  end

  it 'CNPJ com 13 dígitos ou broker_id vazio: nao_conferido com pedido_invalido, sem chamar a Justos' do
    [{ 'broker_id' => 'corretora-teste', 'cnpj' => '1234567800019' }, { 'broker_id' => ' ', 'cnpj' => '12345678000190' }]
      .each do |credenciais|
        expect(described_class.new(credenciais).call).to eq(estado: 'nao_conferido', motivo: 'pedido_invalido', capacidades: {})
      end
    expect(a_request(:any, ->(uri) { %w[parceiro.exemplo.test api.justos.com.br].include?(uri.host) })).not_to have_been_made
  end
end
