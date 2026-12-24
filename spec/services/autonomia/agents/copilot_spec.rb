require 'rails_helper'

# #4189: em quantos segundos a resposta do Copiloto já teria saído. Contar de menos é dar por morto quem está respondendo.
RSpec.describe Autonomia::Agents::Copilot do
  let(:agente) { instance_double(Autonomia::Agents::Agent) }

  def com_rodadas(rodadas)
    allow(Autonomia::Agents::Playground).to receive(:rodadas).with(agente).and_return(rodadas)
    described_class.tempo_maximo(agente)
  end

  it 'o agente comum: o relógio, duas idas com as novas tentativas e a última ferramenta; cabe no pedido' do
    # 180 + 2 × (3 × 180 + 1 + 2) + 130
    expect(com_rodadas(max_rodadas: 1, max_segundos: nil)).to eq(1396)
    expect(described_class.tempo_maximo(nil)).to eq(1396)
    expect(described_class.tempo_maximo(nil)).to be < Crm::Ai::InteractiveRequest::TTL
  end

  it 'o agente com ajudante: o prazo da resposta dele no lugar do relógio de sempre' do
    prazo = Autonomia::Agents::Ajudantes::PRAZO_DA_RESPOSTA
    expect(com_rodadas(max_segundos: prazo)).to eq(1396 - 180 + prazo)
  end
end
