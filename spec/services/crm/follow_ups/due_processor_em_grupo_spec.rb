require 'rails_helper'

# Em conversa de grupo do WhatsApp, o que a IA do CRM escreve não sai (#3337). Cada cenário do grupo tem o par individual na
# mesma montagem: só o identificador do contato no canal muda. A IA é sempre dublê.
RSpec.describe Crm::FollowUps::DueProcessor do
  let!(:conta_e_pessoa) { create_account_and_user }
  let(:account) { conta_e_pessoa.first }
  let(:user) { conta_e_pessoa.last }
  let(:grupo) { '120363000000000000@g.us' }
  let(:individual) { '5511999999999@c.us' }
  let(:fala) { 'Você ficou de mandar o documento até sexta.' }
  let(:compositor) { instance_double(Crm::Ai::FollowUpComposer, perform: composicao) }
  let(:composicao) do
    { 'should_send' => true, 'closure_detected' => false, 'confidence' => 0.9, 'message_body' => 'Conseguiu separar o documento?',
      'open_loop' => 'Documento pendente', 'open_loop_source' => fala }
  end

  before do
    travel_to Time.utc(2026, 9, 14, 15)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(
      instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'sk-test', api_base: 'https://api.openai.com', source: :system })
    )
    allow(Crm::Ai::FollowUpComposer).to receive(:new).and_return(compositor)
  end

  def conversa_com(chat_id)
    inbox = create_crm_whatsapp_api_inbox(account: account, members: [user])
    contact = account.contacts.create!(name: 'Contato', custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
    conversation = create_crm_conversation(account: account, inbox: inbox, contact: contact, assignee: user)
    create_incoming_message(conversation: conversation, content: fala).update!(created_at: 3.hours.ago)
    conversation
  end

  def card_com(chat_id, modo: 'auto_send')
    conversation = conversa_com(chat_id)
    pipeline, stage = create_crm_pipeline(account: account, user: user)
    pipeline.update!(metadata: { 'ai' => { 'auto_followup' => { 'enabled' => true, 'mode' => modo }, 'callback_mode' => 'message' } })
    account.crm_cards.create!(pipeline: pipeline, stage: stage, inbox: conversation.inbox, contact: conversation.contact, owner: user,
                              primary_conversation: conversation, title: 'Pedido')
  end

  # O que já estava agendado quando a regra entrou no ar.
  def agendado(card, metadata)
    account.crm_follow_ups.create!(
      card: card, conversation: card.primary_conversation, contact: card.contact, title: 'Retorno', due_at: 10.minutes.ago,
      timezone: 'UTC', automation_mode: :auto_send_message, created_by: user, metadata: { 'message_body' => 'Texto' }.merge(metadata)
    )
  end

  def processar = described_class.new(now: Time.current).perform

  def enviadas(card) = card.primary_conversation.messages.reload.outgoing.pluck(:content)

  describe 'retorno automático (cadência) já agendado' do
    let(:toque) { { 'source' => 'ai_followup', 'touch' => 1 } }

    it 'no grupo, para sem chamar a IA, sem enviar e sem tentar de novo, com o motivo no card' do
      card = card_com(grupo)
      follow_up = agendado(card, toque)

      processar
      processar

      expect(Crm::Ai::FollowUpComposer).not_to have_received(:new)
      expect(enviadas(card)).to be_empty
      expect(follow_up.reload).to be_done
      expect(card.follow_ups.active).to be_empty
      expect(card.reload.metadata.dig('ai', 'auto_followup_state')).to include('active' => false, 'spent' => false,
                                                                               'stopped_reason' => 'whatsapp_group')
      expect(card.activities.where(event_type: 'ai_followup_stopped').sole.payload).to include('reason' => 'whatsapp_group')
    end

    it 'na conversa individual, a IA escreve e a mensagem sai' do
      card = card_com(individual)
      follow_up = agendado(card, toque)

      processar

      expect(enviadas(card)).to eq([composicao['message_body']])
      expect(follow_up.reload).to be_done
    end

    it 'no grupo, o modo que só avisa a equipe continua' do
      card = card_com(grupo, modo: 'ai_reminder')
      follow_up = agendado(card, toque)

      processar

      expect(enviadas(card)).to be_empty
      expect(follow_up.reload).to be_overdue
      expect(follow_up).to be_reminder_only
    end
  end

  describe 'retorno combinado já agendado' do
    let(:retorno) { { 'source' => 'ai_callback', 'requested_at_text' => 'na segunda' } }

    it 'no grupo, vira lembrete para a equipe com o motivo, sem chamar a IA e sem enviar' do
      card = card_com(grupo)
      follow_up = agendado(card, retorno)

      processar
      processar

      expect(Crm::Ai::FollowUpComposer).not_to have_received(:new)
      expect(enviadas(card)).to be_empty
      expect(follow_up.reload).to be_overdue
      expect(follow_up).to be_reminder_only
      expect(follow_up.description).to include(I18n.t('crm.service_reminders.aviso.whatsapp_group', locale: account.locale))
      expect(card.activities.where(event_type: 'follow_up_overdue').sole.payload).to include('reason' => 'whatsapp_group')
    end

    it 'na conversa individual, a IA escreve e a mensagem sai' do
      card = card_com(individual)
      follow_up = agendado(card, retorno)

      processar

      expect(enviadas(card)).to eq([composicao['message_body']])
      expect(follow_up.reload).to be_done
    end
  end

  describe 'lembrete de Atender já agendado' do
    let(:lembrete) { { 'source' => 'service_reminder', 'kind' => 'progress', 'key' => 'progress:1:1' } }

    before { allow(Crm::FollowUps::ServiceReminderScheduler).to receive(:wanted?).and_return(true) }

    it 'no grupo, é cancelado uma vez, com o motivo no card e nada pendente, sem chamar a IA e sem enviar' do
      card = card_com(grupo)
      follow_up = agendado(card, lembrete)
      card.update!(next_follow_up_at: follow_up.due_at)

      processar
      processar

      expect(Crm::Ai::FollowUpComposer).not_to have_received(:new)
      expect(enviadas(card)).to be_empty
      expect(follow_up.reload).to be_canceled
      expect(follow_up.metadata['canceled_reason']).to eq('whatsapp_group')
      expect(card.activities.where(event_type: 'follow_up_canceled').sole.payload)
        .to include('reason' => 'whatsapp_group', 'title' => follow_up.title)
      expect(card.reload).to have_attributes(status: 'open', next_follow_up_at: nil)
    end

    it 'na conversa individual, a IA escreve e a mensagem sai' do
      card = card_com(individual)
      agendado(card, lembrete)

      processar

      expect(enviadas(card)).to eq([composicao['message_body']])
    end
  end

  it 'a mensagem que uma pessoa escreveu e agendou continua saindo no grupo' do
    card = card_com(grupo)
    follow_up = agendado(card, 'message_body' => 'Pessoal, a reunião é às 15h.')

    processar

    expect(enviadas(card)).to eq(['Pessoal, a reunião é às 15h.'])
    expect(follow_up.reload).to be_done
  end

  describe 'ao agendar o retorno combinado' do
    def agendar(card)
      pedido = { detected: true, confidence: 0.9, requested_at: "#{3.days.from_now.strftime('%Y-%m-%d')}T08:00",
                 requested_at_text: 'na quinta às 8h' }
      Crm::FollowUps::CallbackScheduler.new(card: card, callback: pedido).perform
    end

    it 'no grupo, cria só o lembrete para a equipe' do
      card = card_com(grupo)

      expect(agendar(card)).to be_reminder_only
      expect(card.follow_ups.auto_send_message).to be_empty
    end

    it 'na conversa individual, cria a mensagem automática' do
      expect(agendar(card_com(individual))).to be_auto_send_message
    end
  end
end
