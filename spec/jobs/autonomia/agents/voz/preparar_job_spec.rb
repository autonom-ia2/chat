require 'rails_helper'

# #3729 — o job da versão de voz preparada confere de novo antes de pagar o modelo: a instrução ainda é a do hash, ainda
# não há versão dela e o agente não passou do teto do dia.
RSpec.describe Autonomia::Agents::Voz::PrepararJob, type: :job do
  let(:account) { create(:account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', instruction: 'Você é a Bia.',
                                     config: { 'calls' => { 'inbound' => true } })
  end
  let(:preparo) { Autonomia::Agents::Voz::Preparo }
  let(:hash) { preparo.hash_de(preparo.fonte(agent)) }
  let(:instancia) { instance_double(preparo, perform: nil) }

  before { allow(preparo).to receive(:new).and_return(instancia) }

  it 'prepara a instrução do hash enfileirado' do
    described_class.perform_now(agent.id, hash)

    expect(instancia).to have_received(:perform)
  end

  it 'não prepara quando o dono já mudou a instrução, quando a versão já existe ou no teto do dia' do
    described_class.perform_now(agent.id, 'hash-antigo')

    agent.voice_versions.create!(account: account, source_hash: hash, estagio: 'e0', status: 'valida', texto: 'x', modelo: 'm')
    described_class.perform_now(agent.id, hash)

    agent.update!(instruction: 'Outra.')
    novo = preparo.hash_de(preparo.fonte(agent))
    Array.new(preparo::POR_DIA) do |n|
      agent.voice_versions.create!(account: account, source_hash: "h#{n}", estagio: 'e0', status: 'valida', texto: 'x', modelo: 'm')
    end
    described_class.perform_now(agent.id, novo)

    expect(instancia).not_to have_received(:perform)
  end
end
