require 'rails_helper'

# Agente contratado Seguro Auto Justos (#3273): a tabela da cotação de auto e a comissão no acesso.
RSpec.describe 'Tabelas do agente Seguro Auto Justos', type: :model do
  let(:conexao) { ActiveRecord::Base.connection }
  let(:cols) { conexao.columns('autonomia_cotacoes_de_auto').index_by(&:name) }

  it 'dados_pessoais é text (o JSON cifrado com cabeçalho)' do
    expect(cols['dados_pessoais'].type).to eq(:text)
    expect(cols['dados_pessoais'].sql_type).to eq('text')
  end

  it 'jsonb não nulo com hash vazio, planos com lista vazia e proposta nula (R-P14)' do
    hashes = cols.slice('veiculo', 'condicoes', 'opcoes', 'gravado', 'pdf').values
    expect(hashes.map(&:sql_type)).to all(eq('jsonb'))
    expect(hashes.map(&:null)).to all(be(false))
    expect(hashes.map(&:default)).to all(eq('{}'))
    expect([cols['planos'].sql_type, cols['planos'].null, cols['planos'].default]).to eq(['jsonb', false, '[]'])
    expect([cols['proposta'].sql_type, cols['proposta'].null]).to eq(['jsonb', true])
  end

  it 'quote_id, chave_do_pedido e as chaves estrangeiras são obrigatórios' do
    obrigatorias = %w[quote_id chave_do_pedido account_id conversation_id autonomia_agent_id]
    expect(cols.slice(*obrigatorias).values.map(&:null)).to all(be(false))
    expect(cols['expira_em'].type).to eq(:datetime)
  end

  it 'toda FK tem índice, e a mesma cotação pedida de novo tem o seu' do
    colunas = conexao.indexes('autonomia_cotacoes_de_auto').map(&:columns)
    expect(colunas).to include(['account_id'], ['autonomia_agent_id'], %w[conversation_id id], %w[conversation_id chave_do_pedido])
  end

  it 'chaves: conversa e agente em cascata, conta sem cascata' do
    acoes = conexao.foreign_keys('autonomia_cotacoes_de_auto').to_h { |fk| [fk.to_table, fk.on_delete] }
    expect(acoes).to eq('accounts' => nil, 'conversations' => :cascade, 'autonomia_agents' => :cascade)
  end

  it 'comissao_percentual existe no acesso e aceita nulo' do
    coluna = conexao.columns('autonomia_acessos_da_seguradora').find { |c| c.name == 'comissao_percentual' }
    expect([coluna.type, coluna.sql_type, coluna.null, coluna.default]).to eq([:integer, 'smallint', true, nil])
  end
end
