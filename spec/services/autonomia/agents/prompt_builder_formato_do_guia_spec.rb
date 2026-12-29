require 'rails_helper'

# #4082 — o Guia fala com quem trabalha na conta. As regras do atendimento (frase curta, "responda e pare", passar a um
# humano, não usar conhecimento geral) iam junto com a instrução dele e valiam sobre ela.
RSpec.describe Autonomia::Agents::PromptBuilder do
  def instrucoes(config)
    agente = Autonomia::Agents::Agent.new(account: create(:account), name: 'Agente', agent_type: 'custom', instruction: 'Instrução dele.',
                                          config: config)
    described_class.new(agent: agente, query: 'oi').instructions
  end

  let(:regras_do_atendimento) { ['RESPONDA E PARE', 'CONHECIMENTO GERAL DO MUNDO', 'Mídia recebida'] }

  it 'o agente de sistema recebe só a instrução dele e os campos da resposta', :aggregate_failures do
    texto = instrucoes('system_key' => Autonomia::Guide::Seed::SYSTEM_KEY)

    expect(texto).to eq("Instrução dele.\n\n#{Autonomia::Agents::PromptParts::FormatoDoGuia::TEXTO}")
    expect(texto).to include(*described_class::ANSWER_SCHEMA[:schema][:required].map { |campo| "`#{campo}`" })
  end

  it 'o agente que atende cliente continua com as regras dele' do
    expect(instrucoes({})).to include(*regras_do_atendimento)
  end
end
