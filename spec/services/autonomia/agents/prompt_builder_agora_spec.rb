require 'rails_helper'

# #3211 (P6): item `developer` "Agora: …" logo antes da pergunta, em todo agente, com chave de instalação. A Lia recebe
# desde o #3504 (antes ficava de fora).
RSpec.describe Autonomia::Agents::PromptBuilder do
  let(:account) { create(:account, reporting_timezone: 'America/Sao_Paulo') }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Clara', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.')
  end

  before { freeze_time }

  def textos_de(input)
    input.map { |item| item[:content].first[:text] }
  end

  it 'o item Agora vem logo antes da pergunta' do
    input = described_class.new(agent: agente, query: 'Tudo bem?').input

    expect(input[-2]).to eq(role: 'developer',
                            content: [{ type: 'input_text', text: Autonomia::Agents::PromptParts::Agora.texto(account) }])
    expect(input.last[:content].first[:text]).to eq('Tudo bem?')
  end

  it 'a Lia também recebe, logo antes da pergunta (#3504)' do
    lia = Autonomia::Agents::Agent.new(account: account, agent_type: 'insurance_quote', name: 'Lia')
    input = described_class.new(agent: lia, query: 'oi').input

    expect(textos_de(input)[-2]).to eq(Autonomia::Agents::PromptParts::Agora.texto(account))
    expect(textos_de(input).last).to eq('oi')
  end

  it 'com AI_AGENT_DATA_DO_TURNO=false, não entra' do
    with_modified_env(AI_AGENT_DATA_DO_TURNO: 'false') do
      expect(textos_de(described_class.new(agent: agente, query: 'oi').input)).not_to include(a_string_starting_with('Agora:'))
    end
  end

  it 'ausente a chave, entra' do
    expect(textos_de(described_class.new(agent: agente, query: 'oi').input)).to include(a_string_starting_with('Agora:'))
  end
end
