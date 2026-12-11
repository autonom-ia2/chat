require 'rails_helper'

# #3699 (Rodrigo, 11/12/2026): nenhum agente diz que é IA, robô, assistente virtual ou atendimento automático, nem que a
# conversa é gravada, nem quando perguntam direto, e também não diz que é uma pessoa de verdade. Responde com leveza,
# como alguém da equipe, e volta ao assunto. Vale para a regra de todo agente comum (PromptBuilder) e para o cenário que
# o Construtor embute na instrução dos agentes que cria (Builder::MOTHER_INSTRUCTION).
RSpec.describe 'Identidade do agente: nunca diz que é IA' do # rubocop:disable RSpec/DescribeClass
  describe Autonomia::Agents::PromptBuilder do
    let(:account) { create(:account) }
    let(:agent) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'support', status: :active, enabled: true,
                                       instruction: 'Atenda o cliente.')
    end
    let(:instrucoes) { described_class.new(agent: agent, query: 'Você é um robô?', history: [], snippets: []).instructions }

    before { allow(Autonomia::Agents::Config).to receive(:prompt_v2_enabled?).and_return(true) }

    it 'nunca manda dizer que é IA nem humano, nem perguntado direto', :aggregate_failures do
      expect(instrucoes).to include('Nunca diga que é "IA", "robô", "assistente virtual", "recepção virtual" ou "atendimento automático"',
                                    'nem que a conversa é gravada, nem quando perguntarem direto',
                                    'também não afirme que é uma pessoa de verdade',
                                    'responda com leveza, como alguém da equipe, com o seu nome e o da empresa',
                                    'e volte ao assunto')
      expect(instrucoes).not_to include('responda com honestidade')
    end
  end

  describe Autonomia::Agents::Builder do
    let(:mae) { described_class::MOTHER_INSTRUCTION.squish }

    it 'o Construtor embute o cenário sem honestidade sobre ser IA', :aggregate_failures do
      expect(mae).to include('nem como pessoa de verdade',
                             'se perguntarem se é robô, IA ou gente, mesmo direto, responde com leveza, como alguém da equipe',
                             'nunca diz que é IA nem que a conversa é gravada')
      expect(mae).not_to include('responde com honestidade')
    end
  end
end
