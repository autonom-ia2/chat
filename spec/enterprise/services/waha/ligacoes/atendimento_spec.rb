require 'rails_helper'

describe Waha::Ligacoes::Atendimento do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Marina Alves') }
  let(:colega) { create(:user, account: account, role: :agent, name: 'Ana Souza') }
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, aceitar: {}, recusar: {}, encerrar: {}, ligacao: nil,
                                           endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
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

    it 'com a chave da caixa desligada, nem chama o motor' do
      channel.update!(additional_attributes: channel.additional_attributes.merge('c2y_calls' => false))

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallFailed)
      expect(motor).not_to have_received(:aceitar)
    end

    it 'o motor não conhece mais a ligação (404): fecha o registro e avisa o fim, em vez de deixar tocando' do
      allow(motor).to receive(:aceitar).and_raise(Waha::Client::NotFound.new('x', status: 404))

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallAlreadyEnded)
      expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'not_in_engine')
      expect(call.meta.to_h).not_to have_key('atendendo')
      expect(ActionCable.server).to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.ended')).at_least(:once)
    end

    it 'o motor recusou e ainda toca: falhou, a reserva sai e outro atendente pode tentar' do
      allow(motor).to receive(:aceitar).and_raise(Waha::Client::Error.new('x', status: 500))
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'status' => 'ringing' })

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallFailed)
      expect(call.reload.status).to eq('ringing')
      expect(call.meta.to_h).not_to have_key('atendendo')
    end

    describe 'atender sem resposta do motor (timeout)' do
      before { allow(motor).to receive(:aceitar).and_raise(Waha::Client::Timeout.new('x')) }

      it 'o motor diz que atendeu: segue para o áudio' do
        allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'status' => 'in_progress' })

        expect(atendimento.atender).to eq('wss://motor/c2y/calls/audio?token=t')
        expect(call.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: agent.id)
      end

      it 'o motor diz que a ligação acabou: fecha como ele diz' do
        allow(motor).to receive(:ligacao).and_return({ 'id' => 'C1', 'status' => 'no_answer', 'reason' => 'caller_cancelled' })

        expect { atendimento.atender }.to raise_error(Voice::CallErrors::CallAlreadyEnded)
        expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'caller_cancelled')
      end

      it 'não dá para saber: estado incerto, a ligação segue tocando e a reserva sai' do
        allow(motor).to receive(:ligacao).and_raise(Waha::Client::Timeout.new('x'))

        expect { atendimento.atender }.to raise_error(described_class::EstadoIncerto)
        expect(call.reload.status).to eq('ringing')
        expect(call.meta.to_h).not_to have_key('atendendo')
      end
    end

    it 'enquanto um atende (o motor ainda não respondeu), o colega recebe "já atendida"' do
      call.update!(meta: { 'atendendo' => { 'agente_id' => agent.id, 'nome' => 'Marina Alves', 'ate' => 20.seconds.from_now.to_i } })

      expect { atendimento(colega).atender }.to raise_error(Voice::CallErrors::AlreadyAccepted)
      expect(motor).not_to have_received(:aceitar)
    end

    it 'uma ligação por atendente: atender outra desliga a que estava em curso com ele' do
      em_curso = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                               provider: :waha, provider_call_id: 'C0', status: 'in_progress', accepted_by_agent: agent,
                               started_at: 1.minute.ago)

      atendimento.atender

      expect(motor).to have_received(:encerrar).with('C0')
      expect(em_curso.reload).to have_attributes(status: 'completed', end_reason: 'agent_hangup')
    end

    # #3509, revisão: o cliente da ligação feita não pode atender para o silêncio.
    it 'atender uma recebida desliga também a ligação que o atendente estava fazendo, ainda chamando' do
      feita = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                            provider: :waha, provider_call_id: 'S1', direction: :outgoing, status: 'ringing', accepted_by_agent: agent)
      linha = Waha::Ligacoes::LinhaDeSaida.criar!(feita, agent)
      de_colega = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                                provider: :waha, provider_call_id: 'S2', direction: :outgoing, status: 'ringing', accepted_by_agent: colega)

      atendimento.atender

      expect(motor).to have_received(:encerrar).with('S1')
      expect(motor).not_to have_received(:encerrar).with('S2')
      expect(feita.reload).to have_attributes(status: 'no_answer', end_reason: 'cancelled_here')
      expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'missed', 'motivo' => 'cancelada')
      expect(de_colega.reload.status).to eq('ringing')
    end

    it 'a ligação feita não se atende pelo painel (quem atende é o cliente)' do
      call.update!(direction: :outgoing, accepted_by_agent: agent)

      expect { atendimento.atender }.to raise_error(Voice::CallErrors::NotRinging)
      expect(motor).not_to have_received(:aceitar)
      expect(call.reload.status).to eq('ringing')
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

  it 'recusar ou desligar a ligação que o motor não conhece mais (404) fecha o registro' do
    allow(motor).to receive(:recusar).and_raise(Waha::Client::NotFound.new('x', status: 404))
    atendimento.recusar
    expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'not_in_engine')

    em_curso = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C9',
                             status: 'in_progress', accepted_by_agent: agent, started_at: 1.minute.ago)
    allow(motor).to receive(:encerrar).and_raise(Waha::Client::NotFound.new('x', status: 404))
    atendimento(agent, em_curso).desligar
    expect(em_curso.reload).to have_attributes(status: 'completed', end_reason: 'not_in_engine', duration_seconds: be_between(59, 65))
  end

  it 'desliga a ligação em curso com a duração' do
    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: 2.minutes.ago)

    atendimento.desligar

    expect(call.reload).to have_attributes(status: 'completed', end_reason: 'agent_hangup', duration_seconds: be_between(119, 125))
  end

  # #3509: cancelar a ligação feita antes de o cliente atender.
  it 'desligar a ligação feita que ainda chama cancela e a linha diz que foi cancelada' do
    call.update!(direction: :outgoing, accepted_by_agent: agent)
    linha = Waha::Ligacoes::LinhaDeSaida.criar!(call, agent)

    atendimento.desligar

    expect(motor).to have_received(:encerrar).with('C1')
    expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'cancelled_here')
    expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'missed', 'motivo' => 'cancelada')
  end

  it 'recusar a ligação feita é desligar: não troca quem ligou e a linha não fica chamando' do
    call.update!(direction: :outgoing, accepted_by_agent: agent)
    linha = Waha::Ligacoes::LinhaDeSaida.criar!(call, agent)

    atendimento(colega).recusar

    expect(motor).to have_received(:encerrar).with('C1')
    expect(motor).not_to have_received(:recusar)
    expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'cancelled_here', accepted_by_agent_id: agent.id)
    expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'missed', 'motivo' => 'cancelada')
  end

  it 'desligar a ligação feita porque o cartão desistiu de esperar: a linha diz que o cliente não atendeu' do
    call.update!(direction: :outgoing, accepted_by_agent: agent)
    linha = Waha::Ligacoes::LinhaDeSaida.criar!(call, agent)

    atendimento.desligar(sem_resposta: true)

    expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
    expect(linha.reload.content_attributes['waha_call_summary']).to include('motivo' => 'nao_atendeu')
  end

  it 'senha nova do áudio só para quem atendeu, com a ligação em curso' do
    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: Time.current)

    expect(atendimento.endereco_do_audio).to eq('wss://motor/c2y/calls/audio?token=t')
    expect { atendimento(colega).endereco_do_audio }.to raise_error(Voice::CallErrors::AlreadyAccepted)
  end
end
