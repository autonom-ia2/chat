require 'rails_helper'

# Agente contratado Seguro Garantia (#3967): a tabela da cotação e a trava contra emissão dupla.
RSpec.describe 'Tabelas do agente Seguro Garantia', type: :model do
  let(:conexao) { ActiveRecord::Base.connection }
  let(:tabela) { 'autonomia_cotacoes_de_garantia' }

  it 'só uma emissão por garantia na conta: índice único parcial' do
    indice = conexao.indexes(tabela).find { |item| item.name == 'idx_autonomia_cotacoes_de_garantia_uma_emissao' }

    expect([indice.unique, indice.columns, indice.where]).to eq([true, %w[account_id chave_da_garantia], '(emissao_estado IS NOT NULL)'])
  end

  it 'chaves: conversa e agente em cascata, conta sem cascata' do
    acoes = conexao.foreign_keys(tabela).to_h { |fk| [fk.to_table, fk.on_delete] }

    expect(acoes).to eq('accounts' => nil, 'conversations' => :cascade, 'autonomia_agents' => :cascade)
  end
end
