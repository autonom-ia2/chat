require 'rails_helper'

# #3606 V8 — a ligação da agente que a ponte de voz não levou até o fim: a ponte morreu com ela em curso (linha muda),
# o cliente desligou a linha muda antes da varredura, ou o motor a encerrou por falha com a ponte de pé. Nos três, a
# equipe fica sabendo e chama o cliente por escrito (Ia::FimRuim), uma vez por ligação; ao cliente não vai texto nosso.
describe Waha::Ligacoes::Ia::SemPonte do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:bia) { criar_principal(account, nome: 'Bia') }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, encerrar: nil) }
  let(:da_agente) { em_curso('C1', comecou_ha: 1.minute) }

  before do
    allow(ActionCable.server).to receive(:broadcast)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(Waha::Ligacoes::Ia::FimRuim).to receive(:avisar!)
  end

  def em_curso(provider_call_id, comecou_ha:, meta: { 'agente_ia' => bia.id }, **atributos)
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: provider_call_id, status: 'in_progress', started_at: comecou_ha.ago,
                  meta: meta, **atributos)
  end

  def encerrada(provider_call_id, encerrou_ha:, end_reason: 'remote_hangup', meta: {})
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: provider_call_id, status: 'completed', end_reason: end_reason,
                  started_at: (encerrou_ha + 1.minute).ago,
                  meta: { 'agente_ia' => bia.id, 'ended_at' => encerrou_ha.ago.to_i }.merge(meta))
  end

  describe 'em curso sem sinal de vida' do
    it 'encerra no motor, fecha como caiu e leva ao fim ruim' do
      da_agente

      described_class.varrer

      expect(motor).to have_received(:encerrar).with('C1')
      expect(da_agente.reload).to have_attributes(status: 'completed', end_reason: Waha::Ligacoes::Ia::Ponte::CAIU)
      expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).with(call: da_agente, agent: bia, motivo: :ponte_parou)
    end

    it 'a ponte está viva: não mexe' do
      Waha::Ligacoes::Ia::SinalDeVida.renovar(da_agente.id)

      described_class.varrer

      expect(da_agente.reload.status).to eq('in_progress')
      expect(Waha::Ligacoes::Ia::FimRuim).not_to have_received(:avisar!)
    ensure
      Waha::Ligacoes::Ia::SinalDeVida.apagar(da_agente.id)
    end

    it 'a que acabou de ser atendida ainda tem o prazo do primeiro sinal' do
      recente = em_curso('C2', comecou_ha: 5.seconds)

      described_class.varrer

      expect(recente.reload.status).to eq('in_progress')
    end

    it 'a ligação de uma pessoa da equipe, ou que uma pessoa assumiu, não é da ponte: não mexe' do
      pessoa = create(:user, account: account, role: :agent)
      da_pessoa = em_curso('C3', comecou_ha: 5.minutes, meta: {}, accepted_by_agent: pessoa)
      assumida = em_curso('C4', comecou_ha: 5.minutes, accepted_by_agent: pessoa)

      described_class.varrer

      expect(da_pessoa.reload.status).to eq('in_progress')
      expect(assumida.reload.status).to eq('in_progress')
      expect(Waha::Ligacoes::Ia::FimRuim).not_to have_received(:avisar!)
    end

    it 'de ponta a ponta: nenhuma mensagem pública ao cliente; a nota diz o motivo e para chamar o cliente por escrito' do
      allow(Waha::Ligacoes::Ia::FimRuim).to receive(:avisar!).and_call_original
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar!)
      Autonomia::Agents::AgentInbox.create!(agent: bia, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
      da_agente

      described_class.varrer

      conversa = da_agente.conversation
      expect(conversa.messages.where(private: false, message_type: :outgoing)).to be_empty
      expect(conversa.messages.where(private: true).sole.content)
        .to eq("#{I18n.t('autonomia.voz.fim_ruim.nota.ponte_parou', agente: 'Bia')} #{I18n.t('autonomia.voz.fim_ruim.retorno')}")
      expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
    end

    it 'duas varreduras seguidas não repetem a nota nem o aviso' do
      da_agente

      2.times { described_class.varrer }

      expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).once
    end
  end

  describe 'encerrada pelo motor sem a ponte ter tratado o fim' do
    it 'sem a marca da ponte (ela morreu e o cliente desligou a linha muda): fim ruim como ponte parou' do
      call = encerrada('C5', encerrou_ha: 2.minutes)

      described_class.varrer

      expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).with(call: call, agent: bia, motivo: :ponte_parou)
    end

    it 'com a ponte de pé, mas o motor encerrou por falha: fim ruim como o motor caiu' do
      call = encerrada('C6', encerrou_ha: 2.minutes, end_reason: 'media_failed', meta: { 'ponte_fim' => true })

      described_class.varrer

      expect(Waha::Ligacoes::Ia::FimRuim).to have_received(:avisar!).with(call: call, agent: bia, motivo: :motor_sumiu)
    end

    it 'não mexe no fim normal, no que já teve fim ruim, nem no que a ponte ainda pode estar tratando' do
      encerrada('C7', encerrou_ha: 2.minutes, meta: { 'ponte_fim' => true })
      encerrada('C8', encerrou_ha: 2.minutes, end_reason: 'media_failed', meta: { 'fim_ruim' => 'ia_caiu' })
      encerrada('C9', encerrou_ha: 10.seconds)
      encerrada('C10', encerrou_ha: 30.minutes)

      described_class.varrer

      expect(Waha::Ligacoes::Ia::FimRuim).not_to have_received(:avisar!)
    end
  end

  it 'o SemPonteJob roda a varredura' do
    allow(described_class).to receive(:varrer)

    Waha::Ligacoes::Ia::SemPonteJob.perform_now

    expect(described_class).to have_received(:varrer)
  end
end
