require 'rails_helper'

# #3606 — a ligação da agente terminou mal (caiu, sem crédito, sem som, a ponte parou): a equipe recebe uma nota com o
# motivo e "chame o cliente por escrito", e é avisada. Ao cliente não vai texto nosso (R19: o cliente só lê o que o modelo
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

  it 'motivo desconhecido é erro de programação, não um fim silencioso' do
    expect { described_class.avisar!(call: call, agent: bia, motivo: :outro) }.to raise_error(ArgumentError)
  end
end
