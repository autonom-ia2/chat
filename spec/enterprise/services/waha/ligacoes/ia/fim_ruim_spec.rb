require 'rails_helper'

# #3606 — a ligação da agente terminou mal (caiu, sem crédito, sem som, a ponte parou): a equipe recebe uma nota com o
# motivo e quem segue com o cliente, e é avisada. Ao cliente não vai texto nosso (R19: o cliente só lê o que o modelo
# escreveu).
describe Waha::Ligacoes::Ia::FimRuim do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'completed')
  end
  let(:bia) { criar_principal(account, nome: 'Bia') }
  let(:espelho) { create(:agent_bot, account: account) }

  before do
    Autonomia::Agents::AgentInbox.create!(agent: bia, inbox: inbox, account: account, agent_bot: espelho)
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive_messages(avisar!: true, passar!: true)
    allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(nil)
    allow(Autonomia::Agents::Voz::DepoisDaLigacao).to receive(:pedir)
  end

  def publicas = conversation.messages.where(private: false, message_type: :outgoing)
  def notas = conversation.messages.where(private: true)

  (described_class::MOTIVOS - [:sem_credito]).each do |motivo|
    it "#{motivo}: a equipe recebe a nota com o motivo e o próximo passo, e é avisada; ao cliente, nada" do
      described_class.avisar!(call: call, agent: bia, motivo: motivo)

      expect(publicas).to be_empty
      expect(notas.sole).to have_attributes(sender_type: 'AgentBot', sender_id: espelho.id)
      nota = [I18n.t("autonomia.voz.fim_ruim.nota.#{motivo}", agente: 'Bia'), I18n.t('autonomia.voz.fim_ruim.retorno')].join(' ')
      expect(notas.sole.content).to eq(nota)
      expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
        .with(agent: bia, conversation: conversation, reason: described_class::RAZAO)
    end
  end

  it 'sem crédito: a IA de Atribuição usa a mesma chave e não leria a conversa; a passagem para a equipe é direta' do
    described_class.avisar!(call: call, agent: bia, motivo: :sem_credito)

    expect(publicas).to be_empty
    expect(notas.sole.content).to include(I18n.t('autonomia.voz.fim_ruim.nota.sem_credito', agente: 'Bia'),
                                          I18n.t('autonomia.voz.fim_ruim.retorno'))
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:passar!).with(bia, conversation)
    expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar!)
  end

  it 'uma vez por ligação: a segunda chamada (a ponte e a varredura) não repete a nota nem o aviso' do
    2.times { described_class.avisar!(call: call, agent: bia, motivo: :ponte_parou) }

    expect(notas.count).to eq(1)
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!).once
    expect(call.reload.meta['fim_ruim']).to eq('ponte_parou')
  end

  it 'a nota que falha não impede o aviso à equipe' do
    allow(Messages::MessageBuilder).to receive(:new).and_raise(ActiveRecord::ActiveRecordError, 'o banco recusou')

    described_class.avisar!(call: call, agent: bia, motivo: :ia_caiu)

    expect(notas).to be_empty
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
  end

  describe 'quem segue com o cliente (#3606: o turno de depois)' do
    def escreve_depois(valor)
      bia.update!(config: bia.config.merge('calls' => { 'inbound' => true, 'escreve_depois' => valor }))
    end

    it 'com a opção escreve_depois e a conversa com a agente: a nota diz que ela vai escrever, e o turno de depois é pedido' do
      escreve_depois(true)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(Autonomia::Agents::AgentInbox.find_by(agent: bia))

      described_class.avisar!(call: call, agent: bia, motivo: :ia_caiu)

      expect(notas.sole.content).to eq([I18n.t('autonomia.voz.fim_ruim.nota.ia_caiu', agente: 'Bia'),
                                        I18n.t('autonomia.voz.fim_ruim.retorno_da_agente', agente: 'Bia')].join(' '))
      expect(Autonomia::Agents::Voz::DepoisDaLigacao).to have_received(:pedir).with(call)
      expect(publicas).to be_empty
    end

    it 'com a opção desligada (o padrão): a nota pede que a equipe chame o cliente; o turno de depois só responde o que ele escreveu' do
      escreve_depois(false)
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(Autonomia::Agents::AgentInbox.find_by(agent: bia))

      described_class.avisar!(call: call, agent: bia, motivo: :ia_caiu)

      expect(notas.sole.content).to end_with(I18n.t('autonomia.voz.fim_ruim.retorno'))
      expect(Autonomia::Agents::Voz::DepoisDaLigacao).to have_received(:pedir).with(call)
      expect(publicas).to be_empty
    end

    it 'a conversa passou para a equipe: a nota pede que chamem o cliente, e o turno de depois (que vai calar) é pedido' do
      described_class.avisar!(call: call, agent: bia, motivo: :motor_sumiu)

      expect(notas.sole.content).to end_with(I18n.t('autonomia.voz.fim_ruim.retorno'))
      expect(Autonomia::Agents::Voz::DepoisDaLigacao).to have_received(:pedir).with(call)
    end

    it 'sem crédito: a chave não escreve, o turno de depois nem é pedido' do
      allow(Autonomia::Agents::Operate).to receive(:eligible_agent_inbox).and_return(Autonomia::Agents::AgentInbox.find_by(agent: bia))

      described_class.avisar!(call: call, agent: bia, motivo: :sem_credito)

      expect(notas.sole.content).to end_with(I18n.t('autonomia.voz.fim_ruim.retorno'))
      expect(Autonomia::Agents::Voz::DepoisDaLigacao).not_to have_received(:pedir)
    end
  end

  it 'motivo desconhecido é erro de programação, não um fim silencioso' do
    expect { described_class.avisar!(call: call, agent: bia, motivo: :outro) }.to raise_error(ArgumentError)
  end
end
