require 'rails_helper'

# #3273 — o que falta para cotar o Seguro Auto, usado por `VeiculoDoAuto`, `Segurado` e `PedidoDoAuto`.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Falta do
  it 'sem faltando nem extra: lista e hash vazios' do
    falta = described_class.new(codigo: 'zero_km', texto: 'Pergunte se é 0 km.')

    expect(falta).to have_attributes(codigo: 'zero_km', texto: 'Pergunte se é 0 km.', faltando: [], extra: {})
  end

  it 'código e texto são obrigatórios' do
    expect { described_class.new(codigo: 'zero_km') }.to raise_error(ArgumentError)
  end
end
