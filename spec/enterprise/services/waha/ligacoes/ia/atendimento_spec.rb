require 'rails_helper'

# #3530 — a agente de IA atende pela mesma reserva e o mesmo motor do atendente.
describe Waha::Ligacoes::Ia::Atendimento do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { criar_principal(account, nome: 'Bia') }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, aceitar: {}, encerrar: {}, ligacao: { 'status' => 'in_progress' }) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end
  let(:atendimento) { described_class.new(call: call, agent: agent, motor: motor) }

  before do
    allow(ActionCable.server).to receive(:broadcast)
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:atualizar!)
  end

  it 'atende no motor e marca a ligação como da agente, sem atendente da equipe' do
    expect(atendimento.atender).to be(true)

    expect(motor).to have_received(:aceitar).with('C1')
    expect(call.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: nil, started_at: be_present)
    expect(call.meta).to include('agente_ia' => agent.id)
    expect(call.meta).not_to have_key(Waha::Ligacoes::Atendimento::RESERVA)
    expect(Waha::Ligacoes::LinhaDaConversa).to have_received(:atualizar!).with(inbox, 'C1', 'answered', 'agente' => 'Bia', 'agente_ia' => true)
  end

  it 'desiste em silêncio quando alguém da equipe reservou antes' do
    call.update!(meta: { Waha::Ligacoes::Atendimento::RESERVA => { 'agent_id' => 1, 'ate' => 1.minute.from_now.to_i } })

    expect(atendimento.atender).to be(false)
    expect(motor).not_to have_received(:aceitar)
  end

  it 'o motor recusou: solta a reserva para a equipe poder atender' do
    allow(motor).to receive(:aceitar).and_raise(Waha::Client::Error.new('falhou'))
    allow(motor).to receive(:ligacao).and_return({ 'status' => 'ringing' })

    expect(atendimento.atender).to be(false)
    expect(call.reload.status).to eq('ringing')
    expect(call.meta).not_to have_key(Waha::Ligacoes::Atendimento::RESERVA)
  end

  # #3759: a porta oficial fora do ar. Sem a certeza, a pergunta à porta também falharia e a agente seguiria: o cartão
  # sumia da equipe e o cliente ficava tocando sem ninguém.
  it 'a porta oficial diz que a Meta não atendeu: volta para a equipe sem perguntar à porta' do
    allow(motor).to receive(:aceitar).and_raise(Whatsapp::Ligacoes::PortaOficial::NaoAtendeu.new('porta oficial: Errno::ECONNREFUSED'))
    allow(motor).to receive(:ligacao).and_raise(Whatsapp::Ligacoes::PortaOficial::Erro.new('porta oficial: Errno::ECONNREFUSED'))

    expect(atendimento.atender).to be(false)
    expect(motor).not_to have_received(:ligacao)
    expect(call.reload.status).to eq('ringing')
    expect(call.meta).not_to have_key(Waha::Ligacoes::Atendimento::RESERVA)
    expect(ActionCable.server).not_to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.accepted'))
  end

  it 'o atender ficou sem resposta mas o motor atendeu: a agente segue, o cliente não fica numa ligação muda' do
    allow(motor).to receive(:aceitar).and_raise(Waha::Client::Timeout.new('sem resposta'))

    expect(atendimento.atender).to be(true)
    expect(call.reload).to have_attributes(status: 'in_progress', accepted_by_agent_id: nil)
    expect(call.meta).to include('agente_ia' => agent.id)
  end

  it 'o atender e a pergunta ao motor ficaram sem resposta: a agente segue (nunca ligação muda; sem áudio, a ponte desliga)' do
    allow(motor).to receive(:aceitar).and_raise(Waha::Client::Timeout.new('sem resposta'))
    allow(motor).to receive(:ligacao).and_raise(Waha::Client::Timeout.new('sem resposta'))

    expect(atendimento.atender).to be(true)
    expect(call.reload.status).to eq('in_progress')
  end

  it 'enquanto conferia o motor, alguém da equipe reservou: a ligação é da equipe' do
    allow(motor).to receive(:aceitar) do
      call.update!(meta: call.meta.merge(Waha::Ligacoes::Atendimento::RESERVA => { 'user_id' => 99, 'ate' => 1.minute.from_now.to_i }))
      raise Waha::Client::Timeout, 'sem resposta'
    end
    allow(motor).to receive(:ligacao).and_return({ 'status' => 'in_progress' })

    expect(atendimento.atender).to be(false)
    expect(call.reload.status).to eq('ringing')
    expect(call.meta.dig(Waha::Ligacoes::Atendimento::RESERVA, 'user_id')).to eq(99)
    expect(call.meta).not_to have_key('agente_ia')
  end

  it 'atendeu no registro mas o áudio não abriu: fecha como não atendida e a linha fica perdida' do
    allow(motor).to receive(:encerrar)
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:atualizar!)
    atendimento.atender

    atendimento.nao_falou('agent_disconnected')

    expect(motor).to have_received(:encerrar).with('C1')
    expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'agent_disconnected')
    expect(Waha::Ligacoes::LinhaDaConversa).to have_received(:atualizar!).with(inbox, 'C1', 'missed', {})
  end

  it 'desliga no motor e encerra com o motivo e a duração' do
    # Relógio parado já no atender: o travel zera os microssegundos e a duração sairia 41 com o started_at fracionado.
    freeze_time do
      atendimento.atender
      travel(42.seconds)
      atendimento.desligar('agent_hangup')
    end

    expect(motor).to have_received(:encerrar).with('C1')
    expect(call.reload).to have_attributes(status: 'completed', end_reason: 'agent_hangup', duration_seconds: 42)
    expect(described_class.nome_na_linha(call)).to eq('Bia')
    # #3759: o nome fica na ligação: a agente renomeada (ou apagada) não muda o "Atendida por" das ligações antigas.
    expect(call.meta).to include('agente_ia_nome' => 'Bia')
    Autonomia::Agents::Agent.find(call.meta['agente_ia']).update!(name: 'Outra')
    expect(described_class.nome_na_linha(call.reload)).to eq('Bia')
  end

  it 'desligar a ligação que já acabou não chama o motor' do
    call.update!(status: 'completed')
    atendimento.desligar('agent_hangup')

    expect(motor).not_to have_received(:encerrar)
  end

  # #3530: o dado novo (quem atendeu é a agente, sem atendente da equipe) passa pela linha WAHA de verdade e pelo que
  # o painel serializa da conversa e da mensagem. Sem stub: foi assim que o Call#to_number da caixa WAHA escapou (#3555).
  it 'a linha WAHA de verdade recebe a agente e a conversa e a mensagem continuam serializando' do
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:atualizar!).and_call_original
    resumo = { 'call_id' => 'C1', 'outcome' => 'ringing', 'is_video' => false, 'at' => Time.current.iso8601 }
    linha = build(:message, message_type: :activity, inbox: inbox, account: account, conversation: conversation,
                            content: 'Ligação de voz recebida', content_attributes: { 'waha_call_summary' => resumo })
    Waha::RichNative::InternalWrite.mark!(linha).save!

    atendimento.atender
    atendimento.desligar('agent_disconnected')

    expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'accepted', 'agente' => 'Bia', 'caiu' => true)
    expect { linha.push_event_data.to_json }.not_to raise_error
    expect { conversation.reload.push_event_data.to_json }.not_to raise_error
    expect { Waha::Ligacoes::Dados.de(call.reload).to_json }.not_to raise_error
  end
end
