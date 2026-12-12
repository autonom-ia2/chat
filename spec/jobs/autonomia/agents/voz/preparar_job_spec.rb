require 'rails_helper'

# #3729 — o job da versão de voz preparada confere de novo antes de pagar o modelo: a instrução ainda é a do hash, ainda
# não há versão dela e o agente não passou do teto do dia.
RSpec.describe Autonomia::Agents::Voz::PrepararJob, type: :job do
  let(:account) { create(:account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Você é a Bia.', config: { 'calls' => { 'inbound' => true } })
  end
  let(:preparo) { Autonomia::Agents::Voz::Preparo }
  let(:hash) { preparo.hash_de(preparo.fonte(agent)) }
  let(:instancia) { instance_double(preparo, perform: nil) }

  before do
    account.enable_features!('agente_voz_live')
    allow(preparo).to receive(:new).and_return(instancia)
  end

  it 'prepara a instrução do hash enfileirado' do
    described_class.perform_now(agent.id, hash)

    expect(instancia).to have_received(:perform)
  end

  it 'com a instrução já mudada, não prepara e solta a trava do hash antigo, que pode voltar' do
    Redis::Alfred.set(preparo.trava(agent.id, 'hash-antigo'), 1)

    described_class.perform_now(agent.id, 'hash-antigo')

    expect(Redis::Alfred.get(preparo.trava(agent.id, 'hash-antigo'))).to be_nil
    expect(instancia).not_to have_received(:perform)
  end

  it 'não prepara quando o dono já mudou a instrução, quando a versão já existe ou no teto do dia' do
    described_class.perform_now(agent.id, 'hash-antigo')

    agent.voice_versions.create!(account: account, source_hash: hash, estagio: 'e0', status: 'valida', texto: 'x', modelo: 'm')
    described_class.perform_now(agent.id, hash)

    agent.update!(instruction: 'Outra.')
    Redis::Alfred.set("autonomia:voz_preparo:dia:#{agent.id}:#{Time.zone.today}", preparo::POR_DIA)
    described_class.perform_now(agent.id, preparo.hash_de(preparo.fonte(agent)))

    expect(instancia).not_to have_received(:perform)
  end

  it 'falha passageira do provedor tenta de novo; a que não passa sozinha desiste sem nova tentativa' do
    agent
    allow(instancia).to receive(:perform).and_raise(Crm::Ai::ResponsesClient::Error.new('fora', status: 503))
    expect { described_class.perform_now(agent.id, hash) }.to have_enqueued_job(described_class)

    allow(instancia).to receive(:perform).and_raise(Crm::Ai::ResponsesClient::Error.new('chave recusada', status: 401))
    expect { described_class.perform_now(agent.id, hash) }.not_to have_enqueued_job(described_class)

    sem_credito = Crm::Ai::ResponsesClient::Error.new('sem crédito', status: 429, code: 'insufficient_quota')
    allow(instancia).to receive(:perform).and_raise(sem_credito)
    expect { described_class.perform_now(agent.id, hash) }.not_to have_enqueued_job(described_class)
  end

  it 'com o agente desligado na espera, não prepara e solta a trava, para o religar poder enfileirar' do
    Redis::Alfred.set(preparo.trava(agent.id, hash), 1)
    agent.update!(enabled: false)

    described_class.perform_now(agent.id, hash)

    expect(Redis::Alfred.get(preparo.trava(agent.id, hash))).to be_nil
    expect(instancia).not_to have_received(:perform)
  end

  it 'sem a chave da conta, desiste e solta a trava' do
    Redis::Alfred.set(preparo.trava(agent.id, hash), 1)
    allow(instancia).to receive(:perform).and_raise(preparo::SemChave)

    described_class.perform_now(agent.id, hash)

    expect(Redis::Alfred.get(preparo.trava(agent.id, hash))).to be_nil
  end
end
