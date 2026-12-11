require 'rails_helper'

# #3642 PR 0: na ligação, as ferramentas de cotação e emissão do modelo saem; as consultas do modelo, as do dono e as
# nativas de quem não mantém a instrução do modelo ficam.
RSpec.describe Autonomia::Agents::Voz::Ferramentas::DoModelo do
  def ferramenta(slug, native: true) = instance_double(Autonomia::Agents::Tools::Bound, slug: slug, native?: native)

  def agente(mantida:, da_base: %w[cotar_seguro_viagem coberturas_dos_planos consultar_condicoes_gerais])
    instance_double(Autonomia::Agents::Agent, instrucao_mantida?: mantida, ferramentas_da_base: da_base)
  end

  let(:tools) do
    [ferramenta('cotar_seguro_viagem'), ferramenta('coberturas_dos_planos'), ferramenta('consultar_condicoes_gerais'),
     ferramenta('cotar_seguro_viagem', native: false), ferramenta('agendar_reuniao')]
  end

  it 'com a instrução do modelo mantida, tira a cotação e deixa as consultas, a HTTP do dono e a agenda' do
    ficam = described_class.na_ligacao(agente(mantida: true), tools)

    expect(ficam.map { |tool| [tool.slug, tool.native?] })
      .to eq([['coberturas_dos_planos', true], ['consultar_condicoes_gerais', true], ['cotar_seguro_viagem', false],
              ['agendar_reuniao', true]])
  end

  it 'sem a instrução do modelo mantida, não tira nada' do
    expect(described_class.na_ligacao(agente(mantida: false), tools)).to eq(tools)
    expect(described_class.fora_da_ligacao(agente(mantida: false))).to eq([])
  end

  it 'as consultas do modelo nunca saem' do
    expect(described_class.fora_da_ligacao(agente(mantida: true))).to eq(['cotar_seguro_viagem'])
  end
end
