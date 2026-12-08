require 'rails_helper'

describe Waha::Ligacoes::Atendimento do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Marina Alves') }
  let(:colega) { create(:user, account: account, role: :agent, name: 'Ana Souza') }
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, aceitar: {}, recusar: {}, encerrar: {}, endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before { allow(ActionCable.server).to receive(:broadcast) }

  def atendimento(quem = agent, ligacao = call)
    described_class.new(call: ligacao, agent: quem, motor: motor)
  end

  describe '#atender' do
    it 'atende no motor, assume a conversa e devolve o endereço do áudio' do
      expect(atendimento.atender).to eq('wss://motor/c2y/calls/audio?token=t')

      expect(motor).to have_received(:aceitar).with('C1')
      expect(call.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: agent.id, started_at: be_present)
      expect(conversation.reload.assignee).to eq(agent)
      expect(ActionCable.server).to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.accepted')).at_least(:once)
    end

    it 'o segundo a atender recebe "já atendida" e o motor não é chamado de novo' do
      atendimento.atender

      expect { atendimento(colega).atender }.to raise_error(Voice::CallErrors::AlreadyAccepted)
      expect(motor).to have_received(:aceitar).once
    end

    it 'sem o segredo do áudio, nem chama o motor (o celular segue tocando)' do
      with_modified_env(C2Y_CALLS_WS_SECRET: '') do
        expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallFailed)
      end
      expect(motor).not_to have_received(:aceitar)
      expect(call.reload.status).to eq('ringing')
    end

    it 'motor sem a ligação: "já terminou"; motor com erro: falhou, e nada muda' do
      allow(motor).to receive(:aceitar).and_raise(Waha::Client::NotFound.new('x', status: 404))
      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallAlreadyEnded)

      allow(motor).to receive(:aceitar).and_raise(Waha::Client::Error.new('x', status: 500))
      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallFailed)
      expect(call.reload.status).to eq('ringing')
    end

    it 'uma ligação por atendente: atender outra desliga a que estava em curso com ele' do
      em_curso = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                               provider: :waha, provider_call_id: 'C0', status: 'in_progress', accepted_by_agent: agent,
                               started_at: 1.minute.ago)

      atendimento.atender

      expect(motor).to have_received(:encerrar).with('C0')
      expect(em_curso.reload).to have_attributes(status: 'completed', end_reason: 'agent_hangup')
    end

    it 'tocar em "Atender" numa ligação que um colega já pegou não derruba a do atendente' do
      em_curso = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                               provider: :waha, provider_call_id: 'C0', status: 'in_progress', accepted_by_agent: agent,
                               started_at: 1.minute.ago)
      call.update!(status: 'in_progress', accepted_by_agent: colega)

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::AlreadyAccepted)
      expect(motor).not_to have_received(:encerrar)
      expect(em_curso.reload.status).to eq('in_progress')
    end

    it 'o motor não atendeu a nova (o cliente desistiu): a ligação em curso do atendente não cai' do
      em_curso = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                               provider: :waha, provider_call_id: 'C0', status: 'in_progress', accepted_by_agent: agent,
                               started_at: 1.minute.ago)
      allow(motor).to receive(:aceitar).and_raise(Waha::Client::NotFound.new('x', status: 404))

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallAlreadyEnded)
      expect(motor).not_to have_received(:encerrar)
      expect(em_curso.reload.status).to eq('in_progress')
    end

    it 'duas ligações ao mesmo tempo na mesma caixa, cada uma com um atendente' do
      outra = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                            provider: :waha, provider_call_id: 'C2', status: 'ringing')

      atendimento.atender
      atendimento(colega, outra).atender

      expect(call.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: agent.id)
      expect(outra.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: colega.id)
    end
  end

  it 'recusa só a que ainda toca' do
    atendimento.recusar

    expect(motor).to have_received(:recusar).with('C1')
    expect(call.reload).to have_attributes(status: 'rejected', end_reason: 'agent_rejected')
  end

  it 'desliga a ligação em curso com a duração' do
    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: 2.minutes.ago)

    atendimento.desligar

    expect(call.reload).to have_attributes(status: 'completed', end_reason: 'agent_hangup', duration_seconds: be_between(119, 125))
  end

  it 'senha nova do áudio só para quem atendeu, com a ligação em curso' do
    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: Time.current)

    expect(atendimento.endereco_do_audio).to eq('wss://motor/c2y/calls/audio?token=t')
    expect { atendimento(colega).endereco_do_audio }.to raise_error(Voice::CallErrors::AlreadyAccepted)
  end
end
