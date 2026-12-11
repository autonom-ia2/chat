require 'rails_helper'

# #3642 A1 — a tabela da espera de cada nativa na ligação: só nativa que existe, janela entre a padrão e o teto, e a
# emissão nunca repete.
RSpec.describe Waha::Ligacoes::Ia::EsperaDaFerramenta::PorFerramenta do
  let(:espera) { Waha::Ligacoes::Ia::EsperaDaFerramenta }

  it 'só fala de nativa do catálogo' do
    expect(described_class::MEDIDAS.keys - Autonomia::Agents::Tools::Registry.slugs).to be_empty
  end

  it 'a janela da lenta fica acima da padrão e abaixo do teto da Ponte' do
    janelas = described_class::MEDIDAS.values.filter_map { |medida| medida[:janela] }

    expect(janelas).to all(be > espera::JANELA).and all(be < espera::PRAZO)
  end

  it 'a emissão nunca repete; a cotação repete' do
    expect(described_class::MEDIDAS.select { |_, medida| medida[:repete] == false }.keys)
      .to contain_exactly('gerar_proposta_seguro_viagem', 'gerar_proposta_seguro_auto')
    expect(described_class::MEDIDAS.dig('cotar_seguro_auto', :repete)).to be(true)
  end
end
