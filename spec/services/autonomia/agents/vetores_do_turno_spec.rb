require 'rails_helper'

RSpec.describe Autonomia::Agents::VetoresDoTurno do
  let(:agente) { Autonomia::Agents::Agent.create!(account: create(:account), name: 'Guia', agent_type: 'custom', instruction: 'Você ajuda.') }
  let(:vetor) { Array.new(1536, 0.1) }
  let(:servico) { instance_double(Autonomia::Agents::EmbeddingService, embed: vetor) }

  before { allow(Autonomia::Agents::EmbeddingService).to receive(:new).and_return(servico) }

  it 'a mesma mensagem, em duas buscas do turno, paga um vetor só', :aggregate_failures do
    vetores = described_class.new
    Autonomia::Agents::Retriever.new(agent: agente, vetores: vetores).retrieve('meu canal parou', top_k: 3)
    Autonomia::Agents::Retriever.new(agent: agente, vetores: vetores).retrieve(['meu canal parou', 'canal do WhatsApp parou'])

    expect(servico).to have_received(:embed).with('meu canal parou').once
    expect(servico).to have_received(:embed).with('canal do WhatsApp parou').once
  end

  it 'sem a memória do turno, cada busca paga o seu, como sempre' do
    2.times { Autonomia::Agents::Retriever.new(agent: agente).retrieve('meu canal parou') }

    expect(servico).to have_received(:embed).twice
  end

  it 'a falha não fica guardada: a busca seguinte tenta de novo' do
    vetores = described_class.new
    busca = vetores.lembrando(servico, 'modelo')
    allow(servico).to receive(:embed).and_invoke(->(_) { raise Autonomia::Agents::EmbeddingService::Passageira, 'prazo' }, ->(_) { [0.5] })

    expect { busca.embed('oi') }.to raise_error(Autonomia::Agents::EmbeddingService::EmbeddingError)
    expect(busca.embed('oi')).to eq([0.5])
  end
end
