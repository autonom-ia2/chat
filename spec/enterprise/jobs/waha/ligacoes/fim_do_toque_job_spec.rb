require 'rails_helper'

describe Waha::Ligacoes::FimDoToqueJob do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }

  before { allow(ActionCable.server).to receive(:broadcast) }

  def ligacao(call_id, tocando_ha:, meta: {})
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: call_id, status: 'ringing', meta: meta, created_at: tocando_ha.ago)
  end

  it 'fecha como perdida a ligação que passou do toque do motor e avisa o fim' do
    esquecida = ligacao('C1', tocando_ha: 4.minutes)

    described_class.perform_now

    expect(esquecida.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
    expect(esquecida.conversation.reload.additional_attributes).to include('call_status' => 'no-answer')
    expect(ActionCable.server).to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.ended')).at_least(:once)
  end

  it 'não mexe na que ainda está no tempo do toque nem na que alguém está atendendo agora' do
    recente = ligacao('C2', tocando_ha: 1.minute)
    atendendo = ligacao('C3', tocando_ha: 4.minutes, meta: { 'atendendo' => { 'agente_id' => 1, 'ate' => 10.seconds.from_now.to_i } })

    described_class.perform_now

    expect(recente.reload.status).to eq('ringing')
    expect(atendendo.reload.status).to eq('ringing')
  end

  # #3509: a ligação feita que ficou "chamando" pergunta ao motor antes de fechar: o cliente pode ter atendido.
  describe 'ligação feita' do
    let(:agente) { create(:user, account: account, role: :agent, name: 'Marina Alves') }
    let(:motor) { instance_double(Waha::Ligacoes::Motor, ligacao: nil) }

    before do
      account.enable_features!('ligacoes_no_painel')
      allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    end

    def feita(chamando_ha:)
      call = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                           provider: :waha, provider_call_id: 'C9', direction: :outgoing, status: 'ringing',
                           accepted_by_agent: agente, created_at: chamando_ha.ago)
      [call, Waha::Ligacoes::LinhaDeSaida.criar!(call, agente)]
    end

    it 'o motor não a conhece mais: fecha e põe na linha que o cliente não atendeu' do
      call, linha = feita(chamando_ha: 4.minutes)

      described_class.perform_now

      expect(motor).to have_received(:ligacao).with('C9')
      expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
      expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'missed', 'motivo' => 'nao_atendeu')
    end

    it 'o cliente atendeu e o aviso se perdeu: fica em curso, nunca "não atendeu"' do
      call, linha = feita(chamando_ha: 4.minutes)
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C9', 'status' => 'in_progress', 'answeredAt' => 1_700_000_000 })

      described_class.perform_now

      expect(call.reload).to have_attributes(status: 'in_progress', started_at: Time.zone.at(1_700_000_000))
      expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'accepted')
    end

    it 'o motor diz que já acabou: fecha com o motivo dele' do
      call, = feita(chamando_ha: 4.minutes)
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C9', 'status' => 'no_answer', 'reason' => 'busy' })

      described_class.perform_now

      expect(call.reload).to have_attributes(status: 'no_answer', end_reason: 'busy')
    end

    it 'o motor ainda chama ou não responde: espera, e só depois de muito tempo fecha' do
      recente, = feita(chamando_ha: 4.minutes)
      allow(motor).to receive(:ligacao).and_return({ 'id' => 'C9', 'status' => 'ringing' })
      described_class.perform_now
      expect(recente.reload.status).to eq('ringing')

      allow(motor).to receive(:ligacao).and_raise(Waha::Client::Timeout.new('x'))
      described_class.perform_now
      expect(recente.reload.status).to eq('ringing')

      recente.update!(created_at: 16.minutes.ago)
      described_class.perform_now
      expect(recente.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
    end
  end
end
