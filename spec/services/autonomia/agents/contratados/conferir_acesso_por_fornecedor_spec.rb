require 'rails_helper'

# #3273: o `ConferirAcesso` escolhe a conferência e as colunas pelo fornecedor do modelo (`Seguradoras::Fornecedores`).
# Um 2º fornecedor de teste, com campos que não são login/senha, prova que nada ficou preso à Universal: a conferência é
# a dele, cada campo vai para a coluna do mapa e a linha grava o fornecedor. O modelo de teste copia a entrada da
# Universal e muda só o fornecedor.
RSpec.describe Autonomia::Agents::Contratados::ConferirAcesso do
  let(:account) { create(:account) }
  let(:resultado_da_conferencia) { { estado: 'ok', motivo: nil, capacidades: {} } }
  let(:conferencia_de_teste) do
    resultado = resultado_da_conferencia
    Class.new do
      define_method(:initialize) { |credenciais| @credenciais = credenciais }
      define_method(:call) { resultado }
    end
  end
  let(:contratado) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Contratado', agent_type: 'sdr',
                                     config: { 'contratado' => { 'modelo' => 'modelo_teste', 'nome_agente' => 'Ana',
                                                                 'nome_corretora' => 'Corretora Exemplo', 'sobre_corretora' => '' } })
  end

  before do
    enable_test_encryption!
    stub_const('ConferenciaDoFornecedorDeTeste', conferencia_de_teste)
    campos = [{ nome: 'chave', coluna: :login }, { nome: 'token', coluna: :senha, segredo: true }]
    fornecedores = Autonomia::Seguradoras::Fornecedores::CATALOGO
    stub_const('Autonomia::Seguradoras::Fornecedores::CATALOGO',
               fornecedores.merge('teste' => { campos: campos, codigos: %w[codigo_do_teste],
                                               conferencia: 'ConferenciaDoFornecedorDeTeste' }))
    modelos = Autonomia::Agents::Contratados::MODELOS
    stub_const('Autonomia::Agents::Contratados::MODELOS',
               modelos.merge('modelo_teste' => modelos.fetch('seguro_viagem_universal').merge(seguradora: 'teste')))
  end

  it 'aceito: confere na conferência do fornecedor e grava cada campo na coluna do mapa, com o fornecedor' do
    expect(ConferenciaDoFornecedorDeTeste).to receive(:new)
      .with({ 'chave' => 'chave-teste', 'token' => ' token-teste ' }).and_call_original

    acesso = described_class.new(agent: contratado, chave: 'chave-teste', token: ' token-teste ').call

    expect(acesso).to be_persisted
    expect(acesso.reload).to have_attributes(login: 'chave-teste', senha: ' token-teste ', seguradora: 'teste', estado: 'ok',
                                             login_dica: 'ch•••te')
    expect(acesso.conferido_em).to be_present
  end

  describe 'fornecedor que recusa' do
    let(:resultado_da_conferencia) { { estado: 'recusado', motivo: 'codigo_do_teste', capacidades: {} } }

    it 'devolve a tentativa com o fornecedor e o código dele, sem gravar nem levar as credenciais' do
      acesso = described_class.new(agent: contratado, chave: 'chave-teste', token: ' token-teste ').call

      expect(acesso).to have_attributes(seguradora: 'teste', estado: 'recusado', motivo: 'codigo_do_teste', login: nil, senha: nil)
      expect(acesso).not_to be_persisted
      expect(Autonomia::Agents::AcessoDaSeguradora.count).to eq(0)
    end
  end
end
