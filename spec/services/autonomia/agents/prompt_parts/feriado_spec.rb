require 'rails_helper'

# #4087: o agente dos Primeiros passos não promete a equipe num feriado nacional.
RSpec.describe Autonomia::Agents::PromptParts::Feriado do
  let(:account) { create(:account, reporting_timezone: 'America/Sao_Paulo') }

  def agente(config: { 'primeiros_passos' => true }, conta: account)
    Autonomia::Agents::Agent.new(account: conta, name: 'Duda', agent_type: 'custom', config: config)
  end

  def em(*hora, &)
    travel_to(Time.find_zone('America/Sao_Paulo').local(*hora), &)
  end

  it 'na véspera do Natal, diz o dia do feriado e como falar dele' do
    em(2026, 12, 24, 22, 0) do
      expect(described_class.texto(agente)).to eq("Feriado nacional: sexta-feira, 25/12 (Natal). #{described_class::REGRA}")
    end
  end

  it 'no próprio dia, diz o de hoje e o da semana seguinte' do
    em(2026, 12, 25, 11, 0) do
      expect(described_class.texto(agente)).to start_with('Feriado nacional: sexta-feira, 25/12 (Natal); sexta-feira, 01/01 (Ano-Novo). ')
    end
  end

  it 'o dia é o do fuso da conta, não o do servidor' do
    em(2026, 11, 20, 23, 0) do
      expect(described_class.texto(agente)).to include('sexta-feira, 20/11 (Consciência Negra)')
    end
  end

  it 'sem feriado por perto, nada' do
    em(2026, 12, 9, 11, 0) { expect(described_class.texto(agente)).to be_nil }
  end

  it 'só para o agente que os Primeiros passos criaram' do
    em(2026, 12, 25, 11, 0) { expect(described_class.texto(agente(config: {}))).to be_nil }
  end

  it 'conta fora do Brasil não tem o feriado daqui' do
    em(2026, 12, 25, 11, 0) do
      expect(described_class.texto(agente(conta: create(:account, reporting_timezone: 'Europe/Lisbon')))).to be_nil
      expect(described_class.texto(agente(conta: create(:account, reporting_timezone: 'America/Manaus')))).to include('Natal')
    end
  end

  it 'todo feriado da tabela tem nome' do
    expect(described_class::NOMES.keys).to match_array(Crm::Calendar::Holidays::FIXED.values + Crm::Calendar::Holidays::MOVABLE.values)
  end

  describe 'no pedido do agente' do
    def itens(agent)
      Autonomia::Agents::PromptBuilder.new(agent: agent, query: 'Vocês atendem hoje?').input.map { |item| item[:content].first[:text] }
    end

    it 'vai junto do "Agora", no atendimento e no ensaio' do
      em(2026, 12, 25, 11, 0) do
        expect(itens(agente)[-2]).to eq("#{Autonomia::Agents::PromptParts::Agora.texto(account)}\n#{described_class.texto(agente)}")
      end
    end

    it 'o dos outros agentes fica igual' do
      em(2026, 12, 25, 11, 0) do
        expect(itens(agente(config: {}))[-2]).to eq(Autonomia::Agents::PromptParts::Agora.texto(account))
      end
    end
  end
end
