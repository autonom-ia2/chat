require 'rails_helper'

# #3606 — a ligação da agente terminou mal (caiu, sem crédito, sem som, a ponte parou): o cliente recebe no WhatsApp
# uma mensagem fixa para seguir por escrito, a equipe recebe uma nota com o motivo e é avisada. Ninguém fica no silêncio.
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
    it "#{motivo}: o cliente recebe a mensagem fixa, a equipe recebe a nota com o motivo e é avisada" do
      described_class.avisar!(call: call, agent: bia, motivo: motivo)

      expect(publicas.count).to eq(1)
      expect(publicas.first).to have_attributes(sender_type: 'AgentBot', sender_id: espelho.id)
      expect(notas.count).to eq(1)
      expect(notas.first.content).to include('Bia')
      expect(notas.first.content).to include(I18n.t('autonomia.voz.fim_ruim.retorno.escrito'))
      expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
        .with(agent: bia, conversation: conversation, reason: described_class::RAZAO)
    end
  end

  it 'sem crédito: a IA de Atribuição usa a mesma chave e não leria a conversa; a passagem para a equipe é direta' do
    described_class.avisar!(call: call, agent: bia, motivo: :sem_credito)

    expect(publicas.count).to eq(1)
    expect(notas.first.content).to include(I18n.t('autonomia.voz.fim_ruim.nota.sem_credito', agente: 'Bia'))
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:passar!).with(bia, conversation)
    expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar!)
  end

  # Regra de identidade (Rodrigo, 09/12): nenhuma mensagem ao cliente diz que é IA nem avisa gravação.
  it 'nenhuma mensagem ao cliente diz que é IA, assistente ou robô, nem fala de gravação' do
    textos = I18n.t('autonomia.voz.fim_ruim.cliente').values + I18n.with_locale(:pt_BR) { I18n.t('autonomia.voz.fim_ruim.cliente').values }

    proibidas = %w[ia ai assistente assistant robô robo bot]
    trechos = %w[inteligência artificial grava record]
    textos.each do |texto|
      palavras = texto.downcase.tr('.,!?:;()', ' ').split
      expect(palavras & proibidas).to be_empty, texto
      expect(trechos.none? { |trecho| texto.downcase.include?(trecho) }).to be(true), texto
    end
  end

  it 'a mensagem ao cliente segue o motivo: sem som diz que a voz não chegou; as outras, que a ligação caiu' do
    outra = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C2',
                          status: 'completed')

    described_class.avisar!(call: call, agent: bia, motivo: :sem_som)
    described_class.avisar!(call: outra, agent: bia, motivo: :ia_caiu)

    expect(publicas.order(:id).pluck(:content)).to eq([I18n.t('autonomia.voz.fim_ruim.cliente.sem_som'),
                                                       I18n.t('autonomia.voz.fim_ruim.cliente.caiu')])
  end

  it 'uma vez por ligação: a segunda chamada (a ponte e a varredura) não repete a mensagem, a nota nem o aviso' do
    2.times { described_class.avisar!(call: call, agent: bia, motivo: :ponte_parou) }

    expect(publicas.count).to eq(1)
    expect(notas.count).to eq(1)
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!).once
    expect(call.reload.meta['fim_ruim']).to eq('ponte_parou')
  end

  it 'fora da janela do canal: o cliente não recebe nada, e a nota diz à equipe que ele ficou sem retorno' do
    allow(conversation).to receive(:can_reply?).and_return(false)
    allow(call).to receive(:conversation).and_return(conversation)

    described_class.avisar!(call: call, agent: bia, motivo: :ia_caiu)

    expect(publicas).to be_empty
    expect(notas.first.content).to include(I18n.t('autonomia.voz.fim_ruim.retorno.sem_retorno'))
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
  end

  it 'a mensagem ao cliente que falha não impede a nota nem o aviso à equipe' do
    # A primeira mensagem é a do cliente (antes da nota): só ela falha.
    vezes = 0
    allow(Messages::MessageBuilder).to receive(:new).and_wrap_original do |original, *argumentos|
      vezes += 1
      raise ActiveRecord::ActiveRecordError, 'o banco recusou' if vezes == 1

      original.call(*argumentos)
    end

    described_class.avisar!(call: call, agent: bia, motivo: :ia_caiu)

    expect(notas.first.content).to include(I18n.t('autonomia.voz.fim_ruim.retorno.sem_retorno'))
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar!)
  end

  it 'motivo desconhecido é erro de programação, não um fim silencioso' do
    expect { described_class.avisar!(call: call, agent: bia, motivo: :outro) }.to raise_error(ArgumentError)
  end
end
