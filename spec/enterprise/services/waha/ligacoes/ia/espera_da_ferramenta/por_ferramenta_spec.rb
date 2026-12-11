require 'rails_helper'

# #3642 A1 — a tabela da espera de cada nativa na ligação: só nativa que existe, janela entre a padrão e o teto, e a
# cotação e a emissão nunca rodam duas ao mesmo tempo.
RSpec.describe Waha::Ligacoes::Ia::EsperaDaFerramenta::PorFerramenta do
  let(:espera) { Waha::Ligacoes::Ia::EsperaDaFerramenta }

  it 'só fala de nativa do catálogo' do
    expect(described_class::MEDIDAS.keys - Autonomia::Agents::Tools::Registry.slugs).to be_empty
  end

  it 'a janela da lenta fica acima da padrão e abaixo do teto da Ponte' do
    janelas = described_class::MEDIDAS.values.filter_map { |medida| medida[:janela] }

    expect(janelas).to all(be > espera::JANELA).and all(be < espera::PRAZO)
  end

  it 'repetem só as consultas da Universal; cotação, plano e emissão esperam a anterior voltar' do
    expect(described_class::MEDIDAS.select { |_, medida| medida[:repete] }.keys)
      .to contain_exactly('situacao_do_pagamento', 'segunda_via_do_voucher')
  end
end
