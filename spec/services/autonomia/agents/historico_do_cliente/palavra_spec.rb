require 'rails_helper'

# #3824 PR 1: a busca por palavra, no dicionário português do Postgres.
RSpec.describe Autonomia::Agents::HistoricoDoCliente::Palavra do
  let(:textos) { ['Bom dia', 'O preço do plano trimestral é R$ 1.290', 'Os preços sobem em janeiro', 'Obrigado'] }

  it 'acha pelo radical, do mais relevante ao menos, e deixa de fora o que não tem nenhuma palavra' do
    expect(described_class.ranquear(textos, 'preço trimestral')).to eq([1, 2])
  end

  it 'aspas e hífen no começo da palavra não mudam o sentido da busca' do
    expect(described_class.ranquear(textos, '-preço "trimestral')).to eq([1, 2])
  end

  it 'sem palavra ou sem texto, nada' do
    expect(described_class.ranquear(textos, '  ')).to eq([])
    expect(described_class.ranquear([], 'preço')).to eq([])
  end
end
