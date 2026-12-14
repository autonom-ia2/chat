require 'rails_helper'

# #3273 — a conferência do login na Universal, separada do `Contratados::ConferirAcesso`: o mesmo resultado de antes
# (estado, motivo e capacidades), sem a data, que quem grava põe.
RSpec.describe Autonomia::Seguradoras::Universal::Conferencia do
  let(:setup_url) { 'https://api-br.universal-assistance.com/v1/Emissor/Setup' }
  let(:conferencia) { described_class.new({ 'login' => 'corretor.teste', 'senha' => 's3nha-teste' }) }

  it '200 no Setup: ok com a tarifa de acordo, mandando o login e a senha nos cabeçalhos' do
    stub = stub_request(:get, setup_url)
           .with(headers: { 'Login' => 'corretor.teste', 'Senha' => 's3nha-teste' })
           .to_return(status: 200, body: file_fixture('../universal/setup.json').read)

    expect(conferencia.call).to eq(estado: 'ok', motivo: nil, capacidades: { 'tarifa_acordo' => true })
    expect(stub).to have_been_requested.once
  end

  it '401 no Setup: recusado com acesso_recusado e sem capacidades' do
    stub_request(:get, setup_url).to_return(status: 401)

    expect(conferencia.call).to eq(estado: 'recusado', motivo: 'acesso_recusado', capacidades: {})
  end

  it 'Setup sem resposta (timeout): nao_conferido com indisponivel, sem levantar' do
    stub_request(:get, setup_url).to_timeout

    expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'indisponivel', capacidades: {})
  end

  it '400 no Setup não é recusa de acesso: nao_conferido com pedido_invalido' do
    stub_request(:get, setup_url).to_return(status: 400, body: '{"status":400}')

    expect(conferencia.call).to eq(estado: 'nao_conferido', motivo: 'pedido_invalido', capacidades: {})
  end
end
