require 'rails_helper'

# #3298 — o runner manda o retorno em mensagem de voz para quem conversa por áudio com o agente de IA (WhatsApp oficial).
RSpec.describe Crm::FollowUps::AutoFollowupRunner do
  let(:transcript_line) { 'Enviei um questionário para a análise da seguradora, e te retorno com um orçamento.' }
  let(:composition) do
    {
      'should_send' => true, 'closure_detected' => false, 'confidence' => 0.9,
      'next_action_owner' => 'terceiro', 'message_kind' => 'aviso_andamento',
      'open_loop' => 'Orçamento prometido, aguardando a seguradora',
      'open_loop_source' => transcript_line,
      'message_body' => 'Ainda estou com a seguradora; assim que retornar eu te trago o orçamento.'
    }
  end
  let(:speech) { instance_double(Crm::Ai::SpeechClient) }

  before do
    travel_to Time.utc(2026, 9, 14, 15)
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    # Fora do grupo de comparação (1 em cada 10 cards).
    stub_const('Crm::FollowUps::DeliveryFormat::COMPARISON_SHARE', 1_000_000_007)
    stub_credential(:hook)
    allow(Crm::Ai::FollowUpComposer).to receive(:new)
      .and_return(instance_double(Crm::Ai::FollowUpComposer, perform: composition))
    allow(Crm::Ai::SpeechClient).to receive(:new).and_return(speech)
  end

  def stub_credential(source)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(
      instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'sk-test', api_base: 'https://api.openai.com', source: source })
    )
  end

  # Conversa no WhatsApp oficial (Cloud), sem ninguém da equipe responsável, conduzida pelo agente, com o cliente
  # mandando áudio dentro das 24 horas.
  def agent_led_conversation(account, user)
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false,
                                      sync_templates: false).inbox
    inbox.add_members([user.id])
    contact = account.contacts.create!(name: 'Ana', phone_number: '+5511987654321')
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
    agent = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true)
    conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Segue a cotação',
                                  sender: create(:agent_bot, account: account), content_attributes: { autonomia_agent_id: agent.id },
                                  created_at: 10.minutes.ago)
    customer_audio(conversation)
    conversation
  end

  # Antes do retorno: com o relógio parado, mensagens da mesma hora empatam na ordem, e a última podia ser este áudio sem arquivo (#3393).
  def customer_audio(conversation)
    audio = conversation.messages.create!(account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :incoming,
                                          content: transcript_line, sender: conversation.contact, created_at: 5.minutes.ago)
    audio.attachments.create!(account_id: conversation.account_id, file_type: :audio, external_url: 'https://example.test/a.ogg')
  end

  def voice_follow_up(format: 'cliente')
    account, user = create_account_and_user
    conversation = agent_led_conversation(account, user)
    inbox = conversation.inbox
    contact = conversation.contact
    pipeline, stage = create_crm_pipeline(account: account, user: user)
    pipeline.update!(metadata: { ai: { auto_followup: { enabled: true, format: format } } })
    card = account.crm_cards.create!(pipeline: pipeline, stage: stage, inbox: inbox, contact: contact,
                                     primary_conversation: conversation, title: 'Ana')
    account.crm_follow_ups.create!(card: card, conversation: conversation, title: 'Retomar', due_at: 10.minutes.ago,
                                   timezone: 'UTC', automation_mode: :auto_send_message, created_by: user,
                                   metadata: { source: 'ai_followup', touch: 1, message_body: 'Olá' })
  end

  it 'sends the follow-up as a voice message in the agent voice and records the format' do
    allow(speech).to receive(:synthesize).and_return('opus-bytes')
    follow_up = voice_follow_up

    result = described_class.new(follow_up: follow_up, now: Time.current).perform

    expect(result.status).to eq(:sent)
    expect(speech).to have_received(:synthesize).with(composition['message_body'], voice: 'marin', instructions: kind_of(String))
    message = follow_up.conversation.messages.outgoing.reorder(:created_at, :id).last
    expect(message.attachments.sole).to be_audio
    expect(message.attachments.sole.meta).to include('transcribed_text' => composition['message_body'])
    expect(message.content_attributes['crm_follow_up_format']).to eq('audio')
    expect(follow_up.reload.metadata).to include('delivery_format' => 'audio', 'delivery_format_reason' => 'cliente_fala_por_audio')
  end

  it 'falls back to text and records why when the voice cannot be made' do
    allow(speech).to receive(:synthesize).and_raise(StandardError, 'quota')
    follow_up = voice_follow_up

    result = described_class.new(follow_up: follow_up, now: Time.current).perform

    expect(result.status).to eq(:sent)
    message = follow_up.conversation.messages.outgoing.reorder(:created_at, :id).last
    expect(message.content).to eq(composition['message_body'])
    expect(message.attachments).to be_empty
    expect(follow_up.reload.metadata).to include('delivery_format' => 'texto', 'delivery_format_reason' => 'falha_no_audio')
  end

  it 'drops the voice and sends text when someone from the team replies during the AI call' do
    follow_up = voice_follow_up
    conversation = follow_up.conversation
    team_reply = lambda do
      conversation.messages.create!(account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :outgoing,
                                    content: 'Oi, aqui é a Carla', sender: follow_up.created_by)
    end
    # A equipe responde enquanto a voz é feita (fora do lock); a decisão refeita no lock vê a resposta.
    allow(speech).to receive(:synthesize) do
      team_reply.call
      'opus-bytes'
    end

    described_class.new(follow_up: follow_up, now: Time.current).perform

    sent = conversation.messages.outgoing.where("content_attributes::text LIKE '%crm_follow_up_id%'").sole
    expect(sent.attachments).to be_empty
    expect(follow_up.reload.metadata).to include('delivery_format' => 'texto', 'delivery_format_reason' => 'pessoa_na_conversa')
  end

  it 'does not make the voice when the decision is text' do
    allow(speech).to receive(:synthesize)
    follow_up = voice_follow_up(format: 'texto')

    described_class.new(follow_up: follow_up, now: Time.current).perform

    expect(speech).not_to have_received(:synthesize)
    expect(follow_up.reload.metadata).to include('delivery_format' => 'texto', 'delivery_format_reason' => 'escolha_texto')
  end

  it 'never makes the voice with the platform key' do
    stub_credential(:system)
    allow(speech).to receive(:synthesize)
    follow_up = voice_follow_up(format: 'audio')

    described_class.new(follow_up: follow_up, now: Time.current).perform

    expect(speech).not_to have_received(:synthesize)
    expect(follow_up.reload.metadata).to include('delivery_format' => 'texto', 'delivery_format_reason' => 'sem_chave_da_conta')
  end

  it 'does not pay for the voice when the customer replied during the AI call' do
    allow(speech).to receive(:synthesize)
    follow_up = voice_follow_up
    runner = described_class.new(follow_up: follow_up, now: Time.current)
    allow(runner).to receive(:new_customer_reply).and_return(follow_up.conversation.messages.incoming.last)

    runner.perform

    expect(speech).not_to have_received(:synthesize)
  end

  it 'never makes voice for a team reminder' do
    follow_up = voice_follow_up
    follow_up.card.pipeline.update!(metadata: { ai: { auto_followup: {
                                      enabled: true, mode: 'ai_reminder', format: 'audio', max_touches: 3, intervals_hours: [6, 72, 168],
                                      allowed_days: [0, 1, 2, 3, 4, 5, 6], quiet_hours: { start: 8, end: 20, tz: 'contact' }
                                    } } })
    allow(speech).to receive(:synthesize)

    described_class.new(follow_up: follow_up, now: Time.current).perform

    expect(speech).not_to have_received(:synthesize)
  end
end
