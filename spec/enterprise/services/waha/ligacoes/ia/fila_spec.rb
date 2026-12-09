require 'rails_helper'

# #3530 — os pedidos do Rails à ponte de voz.
describe Waha::Ligacoes::Ia::Fila do
  let(:call) { instance_double(Call, id: 7) }
  let(:agent) { instance_double(Autonomia::Agents::Agent, id: 3) }

  before { Redis::Alfred.delete(described_class::CHAVE) }
  after { Redis::Alfred.delete(described_class::CHAVE) }

  it 'a ponte recebe o pedido na ordem em que foi feito' do
    described_class.pedir_atendimento(call, agent)

    expect(described_class.proximo(espera: 1)).to include('acao' => 'atender', 'call_id' => 7, 'agent_id' => 3)
  end

  it 'o pedido devolvido (a ponte está parando) volta para a frente da fila' do
    described_class.pedir_atendimento(call, agent)
    described_class.pedir_atendimento(instance_double(Call, id: 8), agent)
    primeiro = described_class.proximo(espera: 1)
    described_class.devolver(primeiro)

    expect(described_class.proximo(espera: 1)['call_id']).to eq(7)
  end

  it 'descarta o pedido vencido (a ligação já parou de tocar)' do
    described_class.pedir_atendimento(call, agent)

    travel(described_class::VALE + 1) { expect(described_class.proximo(espera: 1)).to be_nil }
  end
end
