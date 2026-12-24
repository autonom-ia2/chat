require 'rails_helper'

# #4087 (5.6): o Guia faz o cliente e o agente responde, no modo de prova do motor de atendimento.
RSpec.describe Onboarding::Montagem::Ensaio do
  let(:agente) { Autonomia::Agents::Agent.new(account: create(:account), name: 'Duda', agent_type: 'custom') }
  let(:pedidos) { [] }

  def responde(*respostas)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**pedido|
      pedidos << pedido
      resultado = Autonomia::Agents::AnswerResult.new(reply: respostas.shift, confidence: 1, handoff: { should: false, reason: nil })
      instance_double(Autonomia::Agents::Answerer, answer: resultado)
    end
  end

  it 'conversa em sequência, sem ferramenta' do
    responde('Oi! Qual é o ano?', 'Fazemos, sim.')

    falas = described_class.new(agente: agente, perguntas: ['Tem pneu para Onix?', 'Faz hoje?']).perform

    expect(falas.pluck('resposta')).to eq(['Oi! Qual é o ano?', 'Fazemos, sim.'])
    expect(pedidos).to all(include(prova: true, allow_web_search: false))
    expect(pedidos.last[:history].pluck(:content)).to eq(['Tem pneu para Onix?', 'Oi! Qual é o ano?'])
  end

  it 'para onde a IA parou de responder' do
    responde(nil)

    expect(described_class.new(agente: agente, perguntas: %w[Oi Faz]).perform).to eq([])
  end
end
