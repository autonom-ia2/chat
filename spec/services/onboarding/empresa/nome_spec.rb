require 'rails_helper'

RSpec.describe Onboarding::Empresa::Nome do
  it 'reconhece a mesma empresa escrita de outro jeito' do
    expect(described_class).to be_bate('Pneus Sul', 'PNEUS SUL COMERCIO DE PNEUS LTDA')
    expect(described_class).to be_bate('Pneus Sul', 'pneussul')
    expect(described_class).to be_bate('Casa do Pneu', 'casadopneu')
    expect(described_class).to be_bate('Sodiê Doces', 'SODIE DOCES FRANCHISING LTDA')
  end

  it 'não junta empresas diferentes nem nome curto demais' do
    expect(described_class).not_to be_bate('Pneus Sul', 'PNEUS NORTE LTDA')
    expect(described_class).not_to be_bate('Oi', 'OI TURISMO LTDA')
    expect(described_class).not_to be_bate('', 'PNEUS SUL LTDA')
  end

  it 'a pessoa é a mesma com nome e último sobrenome iguais' do
    expect(described_class).to be_mesma_pessoa('Carla Souza', 'CARLA MARIA DE SOUZA')
    expect(described_class).not_to be_mesma_pessoa('Carla', 'CARLA MARIA DE SOUZA')
    expect(described_class).not_to be_mesma_pessoa('Carla Lima', 'CARLA MARIA DE SOUZA')
  end

  it 'mostra o nome sem a sigla e sem gritar' do
    expect(described_class.para_mostrar('CASA DO PNEU LTDA')).to eq('Casa do Pneu')
    expect(described_class.para_mostrar('iFood')).to eq('iFood')
  end
end
