require 'rails_helper'

RSpec.describe Crm::FollowUps::DeliveryFormat do
  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:user) { account_and_user.last }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false).inbox
  end
  let(:contact) { account.contacts.create!(name: 'Ana', phone_number: '+5511987654321') }
  # Sem responsável: a conversa está com o agente de IA.
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true)
  end
  let(:bot) { create(:agent_bot, account: account) }
  let(:hook_credential) { { api_key: 'sk-test', api_base: 'https://api.openai.com', source: :hook } }
  let(:follow_up) do
    pipeline, stage = create_crm_pipeline(account: account, user: user)
    card = account.crm_cards.create!(pipeline: pipeline, stage: stage, inbox: inbox, contact: contact,
                                     primary_conversation: conversation, title: 'Ana')
    account.crm_follow_ups.create!(card: card, conversation: conversation, title: 'Retomar', due_at: 1.minute.ago,
                                   timezone: 'UTC', automation_mode: :auto_send_message, created_by: user,
                                   metadata: { source: 'ai_followup', touch: 1, message_body: 'Oi' })
  end

  def customer_audio(meta: {})
    message = create_incoming_message(conversation: conversation, content: '')
    message.attachments.create!(account_id: account.id, file_type: :audio, external_url: 'https://example.test/a.ogg', meta: meta)
    message
  end

  def agent_reply
    conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Segue a cotação',
                                  sender: bot, content_attributes: { autonomia_agent_id: agent.id })
  end

  def team_reply
    conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Oi, aqui é a Carla',
                                  sender: user)
  end

  def credential(source)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(
      instance_double(Crm::Ai::CredentialResolver, resolve: hook_credential.merge(source: source))
    )
  end

  def decide(setting: 'cliente', session_open: true, body: 'Oi, Ana! Conseguiu olhar?')
    described_class.new(follow_up: follow_up, setting: setting, session_open: session_open, body: body).decide
  end

  # O grupo de comparação sai do card (1 em cada 10); fixa um card fora dele nos casos que esperam áudio.
  def outside_comparison!
    allow(follow_up).to receive(:card_id).and_return(11)
  end

  before { credential(:hook) }

  it 'sends voice to a customer who talks by voice while the agent leads the conversation, with the account key' do
    agent_reply
    customer_audio
    outside_comparison!

    decision = decide

    expect(decision).to have_attributes(format: 'audio', reason: 'cliente_fala_por_audio', agent: agent)
    expect(decision.credential).to include(source: :hook)
  end

  it 'sends text to a customer who types' do
    agent_reply
    create_incoming_message(conversation: conversation, content: 'Vou ver e te falo')

    expect(decide).to have_attributes(format: 'texto', reason: 'cliente_escreve')
  end

  it 'counts half of the recent customer messages as voice' do
    agent_reply
    customer_audio
    create_incoming_message(conversation: conversation, content: 'Vou ver')
    outside_comparison!

    expect(decide.format).to eq('audio')
  end

  it 'does not count a forwarded audio file as the customer talking' do
    agent_reply
    customer_audio(meta: { 'is_voice_message' => false })

    expect(decide).to have_attributes(format: 'texto', reason: 'cliente_escreve')
  end

  it 'keeps a person of the team speaking in text, even when the account asks for voice' do
    agent_reply
    team_reply
    customer_audio

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'pessoa_na_conversa')
  end

  it 'sends text when someone of the team is responsible for the conversation' do
    # Antes do áudio: o anexo de teste não tem arquivo, e a atualização da conversa transmite as mensagens.
    conversation.update!(assignee: user)
    agent_reply
    customer_audio

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'pessoa_na_conversa')
  end

  it 'sends text while the conversation waits for someone of the team' do
    conversation.update!(additional_attributes: { Conversation::BOT_HANDOFF_WAITING_SINCE_KEY => Time.current.iso8601 })
    agent_reply
    customer_audio

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'pessoa_na_conversa')
  end

  it 'sends text when the agent that led the conversation is paused' do
    agent_reply
    customer_audio
    agent.update!(status: :paused)

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'pessoa_na_conversa')
  end

  it 'ignores earlier automatic follow-ups when finding who leads the conversation' do
    agent_reply
    conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Retorno',
                                  sender: user, content_attributes: { crm_follow_up_id: 99 })
    customer_audio
    outside_comparison!

    expect(decide.format).to eq('audio')
  end

  it 'sends text outside the messaging window' do
    agent_reply
    customer_audio

    expect(decide(setting: 'audio', session_open: false)).to have_attributes(format: 'texto', reason: 'fora_da_janela')
  end

  it 'never uses the platform key for the voice' do
    credential(:system)
    agent_reply
    customer_audio

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'sem_chave_da_conta')
  end

  it 'sends a message with a link as text, with or without http' do
    agent_reply
    customer_audio

    expect(decide(setting: 'audio', body: 'Veja em https://exemplo.test')).to have_attributes(format: 'texto', reason: 'tem_link')
    expect(decide(setting: 'audio', body: 'Veja em www.exemplo.com.br')).to have_attributes(format: 'texto', reason: 'tem_link')
    expect(decide(setting: 'audio', body: 'Me chama em wa.me/5511999999999')).to have_attributes(format: 'texto', reason: 'tem_link')
    expect(decide(setting: 'audio', body: 'Está em seguradora.com.br')).to have_attributes(format: 'texto', reason: 'tem_link')
  end

  it 'honors the always-text choice' do
    agent_reply
    customer_audio

    expect(decide(setting: 'texto')).to have_attributes(format: 'texto', reason: 'escolha_texto')
  end

  it 'sends voice to everyone on the always-voice choice' do
    agent_reply
    create_incoming_message(conversation: conversation, content: 'Vou ver')

    expect(decide(setting: 'audio')).to have_attributes(format: 'audio', reason: 'escolha_audio')
  end

  it 'keeps one in ten cards of the voice cases in text for comparison' do
    agent_reply
    customer_audio
    allow(follow_up).to receive(:card_id).and_return(20)

    expect(decide).to have_attributes(format: 'texto', reason: 'comparacao')
  end

  context 'with the WhatsApp API connector' do
    let(:inbox) { create_crm_whatsapp_api_inbox(account: account, members: [user]) }

    it 'sends text until the connector is proven to send voice' do
      agent_reply
      customer_audio

      expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'canal_sem_voz')
    end
  end

  it 'sends text when the message is longer than a voice message should be' do
    agent_reply
    customer_audio

    long_body = 'a' * (described_class::VOICE_MAX_CHARS + 1)
    expect(decide(setting: 'audio', body: long_body)).to have_attributes(format: 'texto', reason: 'texto_longo')
  end

  it 'sends text when nobody from our side has replied yet' do
    customer_audio

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'sem_resposta_nossa')
  end

  it 'treats a conversation without customer messages as typed' do
    agent_reply

    expect(decide).to have_attributes(format: 'texto', reason: 'cliente_escreve')
  end

  it 'falls back to text and logs when the decision itself fails' do
    agent_reply
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_raise(ActiveRecord::ConnectionTimeoutError)
    allow(Rails.logger).to receive(:warn)

    expect(decide(setting: 'audio')).to have_attributes(format: 'texto', reason: 'erro_na_decisao')
    expect(Rails.logger).to have_received(:warn).with(/delivery_format_failed/)
  end
end
