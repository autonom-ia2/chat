require 'rails_helper'

# #4043 — a descrição do bem que vai ao modelo, sem a placa. Os dados são fictícios.
RSpec.describe Carteira::BemSemPlaca do
  def texto(bem, placa = nil)
    described_class.new(Carteira::Apolice.new(bem: bem, placa: placa)).texto
  end

  it 'tira a placa guardada, escrita de qualquer jeito', :aggregate_failures do
    { 'Carro Exemplo 1.0 Placa: ABC1D23' => 'Carro Exemplo 1.0', 'Carro Exemplo - placa abc-1d23' => 'Carro Exemplo',
      'ABC 1D23 Carro Exemplo 2024' => 'Carro Exemplo 2024', 'Carro Exemplo (Placa:ABC1D23) 2024' => 'Carro Exemplo 2024',
      'Carro Exemplo - ABC1D23 - Cor prata' => 'Carro Exemplo Cor prata', 'Carro Exemplo ABC1D23 ABC1D23' => 'Carro Exemplo',
      'Carro Exemplo Placa:ABC1D23/SP' => 'Carro Exemplo SP', 'Carro/ABC1D23' => 'Carro', 'Carro Placa: ABC–1D23' => 'Carro',
      'Carro ABC  1 D 23' => 'Carro', 'Carro ABC/1D23' => 'Carro', "Carro\u00A0ABC1D23" => 'Carro', 'Placa ABC1D23' => nil,
      'Adaptado à pessoa 🚗 Placa: ABC1D23' => 'Adaptado à pessoa 🚗' }.each do |bem, sobra|
      expect(texto(bem, 'ABC1D23')).to eq(sobra)
    end
    expect(texto('Carro Exemplo ABC1234', 'ABC1234')).to eq('Carro Exemplo')
  end

  it 'sem placa guardada, tira a do Mercosul em qualquer lugar e a antiga só depois de "placa"', :aggregate_failures do
    expect(texto('Carro Exemplo ABC-1D23')).to eq('Carro Exemplo')
    expect(texto('Carro Exemplo ABC1D23 e Outro Carro DEF4G56')).to eq('Carro Exemplo e Outro Carro')
    expect(texto('Carro Exemplo Placa: ABC-1234')).to eq('Carro Exemplo')
    expect(texto('Carro Exemplo Placa: ABC 1D23')).to eq('Carro Exemplo')
  end

  it 'o que não é placa fica como está', :aggregate_failures do
    ['Veículo 0 km sem placa Corolla 2027', 'Veículo sem placa GOL 2024 prata', 'Placa de vidro', 'Rua Exemplo, 100 - ap 21',
     'Rua Exemplo, 100 APT 1B02', 'Carro Exemplo GLA2004', 'Carro XABC1D23'].each do |bem|
      expect(texto(bem)).to eq(bem)
    end
    expect(texto('Carro Exemplo', '')).to eq('Carro Exemplo')
    expect(texto(nil)).to be_nil
    expect(texto('')).to be_nil
  end
end
