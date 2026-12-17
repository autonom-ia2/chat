require 'rails_helper'

# Agente contratado Seguro Garantia (#3967): a tabela da cotação e a da emissão, que é a trava contra emissão dupla.
RSpec.describe 'Tabelas do agente Seguro Garantia', type: :model do
  let(:conexao) { ActiveRecord::Base.connection }

  def ao_apagar(tabela)
    conexao.foreign_keys(tabela).to_h { |fk| [fk.to_table, fk.on_delete] }
  end

  it 'só uma emissão por garantia na conta' do
    indice = conexao.indexes('autonomia_emissoes_de_garantia').find { |item| item.columns == %w[account_id chave_da_garantia] }

    expect(indice.unique).to be(true)
  end

  it 'a cotação sai com a conversa e o agente; a emissão fica', :aggregate_failures do
    expect(ao_apagar('autonomia_cotacoes_de_garantia')).to eq('accounts' => nil, 'conversations' => :cascade, 'autonomia_agents' => :cascade)
    expect(ao_apagar('autonomia_emissoes_de_garantia'))
      .to eq('accounts' => nil, 'conversations' => :nullify, 'autonomia_cotacoes_de_garantia' => :nullify)
  end
end
