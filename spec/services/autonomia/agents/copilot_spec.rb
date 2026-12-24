require 'rails_helper'

# #4189: em quantos segundos a resposta do Copiloto já teria saído. Tem de caber na validade do pedido: depois dela não
# sobra o que olhar.
RSpec.describe Autonomia::Agents::Copilot do
  let(:agente) { instance_double(Autonomia::Agents::Agent) }

  it 'o agente comum: o relógio das ferramentas, a rodada do fim dele e a ida final' do
    allow(Autonomia::Agents::Playground).to receive(:rodadas).with(agente).and_return(max_rodadas: 1, max_segundos: nil)

    expect(described_class.tempo_maximo(agente)).to eq(9.minutes.to_i)
    expect(described_class.tempo_maximo(nil)).to eq(9.minutes.to_i)
  end

  it 'o agente com ajudante leva mais, e ainda cabe na validade do pedido' do
    allow(Autonomia::Agents::Playground).to receive(:rodadas).with(agente)
                                                             .and_return(max_segundos: Autonomia::Agents::Ajudantes::PRAZO_DA_RESPOSTA)

    expect(described_class.tempo_maximo(agente)).to eq(21.minutes.to_i)
    expect(described_class.tempo_maximo(agente)).to be < Crm::Ai::InteractiveRequest::TTL
  end
end
