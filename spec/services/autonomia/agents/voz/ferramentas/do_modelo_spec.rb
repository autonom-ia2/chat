require 'rails_helper'

# #3642 PR 0: na ligação, as ferramentas de cotação e emissão do modelo saem; as consultas do modelo, as do dono e as
# nativas de quem não mantém a instrução do modelo ficam. O contratado com voz.md (Voz::Instrucao.voz?) fica com todas.
RSpec.describe Autonomia::Agents::Voz::Ferramentas::DoModelo do
  def ferramenta(slug, native: true) = instance_double(Autonomia::Agents::Tools::Bound, slug: slug, native?: native)

  def agente(mantida:, voz: false, tipo: 'sdr', da_base: %w[cotar_seguro_viagem coberturas_dos_planos consultar_condicoes_gerais])
    instance_double(Autonomia::Agents::Agent, instrucao_mantida?: mantida, ferramentas_da_base: da_base, agent_type: tipo).tap do |double|
      allow(Autonomia::Agents::Voz::Instrucao).to receive(:voz?).with(double).and_return(voz)
    end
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

  it 'o contratado com voz.md fica com todas: atende só no GPT-Live, e o backend cota e emite', :aggregate_failures do
    expect(described_class.na_ligacao(agente(mantida: true, voz: true), tools)).to eq(tools)
    expect(described_class.fora_da_ligacao(agente(mantida: true, voz: true))).to eq([])
  end

  it 'as consultas do modelo nunca saem' do
    expect(described_class.fora_da_ligacao(agente(mantida: true))).to eq(['cotar_seguro_viagem'])
  end

  # #3824 PR 3: a memória sob demanda vai à ligação; a Lia a tem só no texto (decisão do Rodrigo em 13/12/2026).
  describe 'consultar_historico' do
    let(:historico) { ferramenta(Autonomia::Agents::Tools::Native::ConsultarHistorico::SLUG) }

    it 'vai à ligação do principal e do contratado', :aggregate_failures do
      expect(described_class.na_ligacao(agente(mantida: false, tipo: 'custom'), [historico])).to eq([historico])
      expect(described_class.na_ligacao(agente(mantida: true, voz: true), [historico])).to eq([historico])
    end

    it 'fica fora da ligação da Lia' do
      expect(described_class.na_ligacao(agente(mantida: true, tipo: 'insurance_quote'), [historico])).to be_empty
    end
  end
end
