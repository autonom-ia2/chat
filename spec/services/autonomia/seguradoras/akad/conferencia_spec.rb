require 'rails_helper'

# #3967 — a conferência do acesso da corretora na Akad: um login real, sem Bearer guardado. Só WebMock.
RSpec.describe Autonomia::Seguradoras::Akad::Conferencia do
  let(:login_url) { 'https://akad.exemplo.test/security/connect/token' }
  let(:conferencia) { described_class.new({ 'login' => 'corretora-teste', 'senha' => 'senha de teste' }) }
  let(:ambiente) do
    { AKAD_API_URL: 'https://akad.exemplo.test', AKAD_CHAVE_DE_ASSINATURA: 'assinatura-teste',
      AKAD_CLIENT_ID: 'cliente-teste', AKAD_CLIENT_SECRET: 'segredo-teste' }
  end

  around { |exemplo| with_modified_env(ambiente) { exemplo.run } }

  it 'login aceito: ok, com a senha como foi digitada e as chaves da instalação' do
    login = stub_request(:post, login_url)
            .with(body: { 'grant_type' => 'password', 'username' => 'corretora-teste', 'password' => 'senha de teste',
                          'client_id' => 'cliente-teste', 'client_secret' => 'segredo-teste' },
                  headers: { 'Ocp-Apim-Subscription-Key' => 'assinatura-teste' })
            .to_return(status: 200, body: { access_token: 'bearer-teste', expires_in: 3600 }.to_json)

    expect(conferencia.call).to eq(estado: 'ok', motivo: nil, capacidades: {})
    expect(login).to have_been_requested.once
  end

  it 'usuário ou senha errados (invalid_grant): recusado' do
    stub_request(:post, login_url).to_return(status: 400, body: { error: 'invalid_grant' }.to_json)

    expect(conferencia.call).to eq(estado: 'recusado', motivo: 'acesso_recusado', capacidades: {})
  end

  # A tela nunca pode dizer à corretora que a senha dela está errada por causa da chave da instalação.
  it 'recusa das chaves da instalação: não conferido, nunca recusado', :aggregate_failures do
    [{ status: 400, body: { error: 'invalid_client' }.to_json }, { status: 401, body: { statusCode: 401 }.to_json }].each do |resposta|
      stub_request(:post, login_url).to_return(**resposta)

      expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'indisponivel', capacidades: {})
    end
  end

  it 'sem resposta: não conferido, sem levantar' do
    stub_request(:post, login_url).to_timeout

    expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'indisponivel', capacidades: {})
  end

  it 'sem senha não chama a Akad' do
    expect(described_class.new({ 'login' => 'corretora-teste', 'senha' => ' ' }).call)
      .to eq(estado: 'nao_conferido', motivo: 'pedido_invalido', capacidades: {})
  end

  describe 'sem o endereço da Akad na instalação' do
    let(:ambiente) { super().merge(AKAD_API_URL: nil) }

    it 'não conferido, sem chamar nada' do
      expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'indisponivel', capacidades: {})
    end
  end
end
