require 'rails_helper'

# #3714 — a conta de tokens é a do tokenizador do modelo (o200k_base), a mesma do teto do GPT-Live.
RSpec.describe Autonomia::Agents::OrcamentoDeContexto do
  it 'conta os tokens pelo o200k_base' do
    expect(described_class.tokens('Olá, tudo bem? Você atende por telefone.')).to eq(10)
    expect(described_class.tokens('| Plano 7 | 10049-7 | R$ 7.107,17 | 7 dias |')).to eq(24)
    expect(described_class.tokens(nil)).to eq(0)
  end

  it 'carrega o vocabulário só no primeiro uso, e deixa a carga no log com a conferência' do
    described_class.instance_variable_set(:@contador, nil)
    allow(Rails.logger).to receive(:info)

    2.times { described_class.tokens('oi') }

    expect(Rails.logger).to have_received(:info).with(a_string_including('o200k_base carregado pid=', 'conferencia=10', 'memoria_mb=')).once
    expect(described_class.conferencia).to eq(10)
  end

  it 'cabe até o teto, inclusive' do
    texto = 'Olá, tudo bem? Você atende por telefone.'

    expect(described_class.cabe?(texto, 10)).to be(true)
    expect(described_class.cabe?(texto, 9)).to be(false)
  end
end
