require 'rails_helper'

RSpec.describe Crm::FollowUps::AutoFollowupPlanner do
  def setup_pipeline(account:, user:, config:)
    pipeline, stage = create_crm_pipeline(account: account, user: user)
    pipeline.update!(metadata: { 'ai' => { 'auto_followup' => config.stringify_keys } })
    [pipeline, stage]
  end

  # Conversa WhatsApp-capaz (WAHA, sem janela de 24h) com o número de mensagens de cada lado que o
  # teste precisar, para exercitar a exigência de mão dupla real. account/user/pipeline saem do
  # próprio stage para caber no limite de parâmetros (Metrics/ParameterLists).
  def build_card_with_exchange(stage:, anchor_at:, inbound_count: 2, outbound_count: 2, contact_tz: nil)
    pipeline = stage.pipeline
    account = pipeline.account
    user = pipeline.created_by
    inbox = create_crm_whatsapp_api_inbox(account: account, members: [user])
    contact = account.contacts.create!(name: 'Lead', phone_number: "+55119#{rand(10_000_000..99_999_999)}")
    contact.update!(additional_attributes: { 'timezone' => contact_tz }) if contact_tz
    conversation = create_crm_conversation(account: account, inbox: inbox, contact: contact, assignee: user)
    inbound_count.times { create_incoming_message(conversation: conversation) }
    outbound_count.times do
      conversation.messages.create!(account_id: account.id, inbox_id: inbox.id, message_type: :outgoing, content: 'Oi')
    end
    # A âncora da cadência é a ÚLTIMA mensagem real da conversa (CadenceAnchor), não a última do
    # cliente: por isso o fixture envelhece a mensagem mais recente, seja ela de quem for.
    conversation.messages.reorder(id: :desc).first&.update!(created_at: anchor_at)
    card = account.crm_cards.create!(
      pipeline: pipeline, stage: stage, inbox: inbox, contact: contact,
      primary_conversation: conversation, title: 'Lead'
    )
    [card, conversation]
  end

  # Config padrão para os testes de elegibilidade: quiet_hours cobre o dia inteiro (start=0, end=24)
  # para não interferir no cálculo do due_at — a janela de silêncio tem teste dedicado abaixo.
  def eligible_config(overrides = {})
    { 'enabled' => true, 'intervals_hours' => [20, 72, 168], 'max_touches' => 3,
      'quiet_hours' => { 'start' => 0, 'end' => 24 } }.merge(overrides)
  end

  it 'funil com auto_followup.enabled false retorna 0 e não cria nada' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: { 'enabled' => false })
    build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)

    result = described_class.new(pipeline: pipeline).perform

    expect(result).to eq(0)
    expect(Crm::FollowUp.count).to eq(0)
  end

  it 'card elegível cria o toque 1 (touch=1, source=ai_followup) e o result soma 1' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)

    result = described_class.new(pipeline: pipeline).perform

    expect(result).to eq(1)
    follow_up = card.reload.follow_ups.sole
    expect(follow_up.metadata['source']).to eq('ai_followup')
    expect(follow_up.metadata['touch']).to eq(1)
  end

  it 'card elegível grava o state completo do card com active=true' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)

    described_class.new(pipeline: pipeline).perform

    state = card.reload.metadata['ai']['auto_followup_state']
    expect(state['active']).to be(true)
    expect(state['spent']).to be(false)
    expect(state['touch']).to eq(1)
    expect(state['max_touches']).to eq(3)
    expect(state['next_due_at']).to be_present
  end

  it 'conversa com troca insuficiente (1 inbound) NÃO cria o toque' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    build_card_with_exchange(stage: stage, inbound_count: 1, outbound_count: 2, anchor_at: 21.hours.ago)

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(Crm::FollowUp.count).to eq(0)
  end

  # O motivo da mudança de âncora: o relógio conta da ÚLTIMA MENSAGEM da conversa, não da última
  # fala do cliente. Sem isto, o time podia estar conversando com o cliente agora e o toque saía
  # por cima, porque o relógio tinha começado a correr horas antes.
  it 'mensagem recente do time adia o toque, mesmo com o cliente calado há muito tempo' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    _card, conversation = build_card_with_exchange(stage: stage, anchor_at: 30.hours.ago)
    conversation.messages.create!(account_id: account.id, inbox_id: conversation.inbox_id,
                                  message_type: :outgoing, content: 'Estou verificando aqui, já te falo')

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
  end

  # Mas o toque da própria IA NÃO é conversa: se contasse, cada toque viraria a âncora do seguinte
  # e o espaçamento configurado pelo usuário mudaria sozinho.
  it 'follow-up automático anterior não conta como âncora' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, conversation = build_card_with_exchange(stage: stage, anchor_at: 30.hours.ago)
    conversation.messages.create!(account_id: account.id, inbox_id: conversation.inbox_id,
                                  message_type: :outgoing, content: 'Toque automático anterior')
                .update!(content_attributes: { 'crm_follow_up_id' => 999 })

    expect(described_class.new(pipeline: pipeline).perform).to eq(1)
    expect(card.reload.follow_ups.count).to eq(1)
  end

  # #4265: a propaganda que o cliente manda por lista de transmissão, e que ficou com a equipe, não é conversa com a empresa.
  describe 'com uma propaganda por lista de transmissão depois da última fala' do
    def chega_por_lista(conversation, quando = Time.current)
      create_incoming_message(conversation: conversation)
      conversation.messages.incoming.reorder(id: :desc).first
                  .update!(created_at: quando, content_attributes: { Waha::ListaDeTransmissao::COM_A_EQUIPE => true })
    end

    it 'a contagem não recomeça: o toque sai na hora, e quem falou por último foi a empresa' do
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
      card, conversation = build_card_with_exchange(stage: stage, anchor_at: 30.hours.ago)
      chega_por_lista(conversation)
      planner = described_class.new(pipeline: pipeline)

      expect(planner.perform).to eq(1)
      expect(card.reload.follow_ups.count).to eq(1)
      expect(planner.send(:last_message_role, conversation)).to eq('agent')
    end

    # Velha o bastante para o retorno sair: só a contagem das mensagens dele o segura.
    it 'ela não completa as duas mensagens que o cliente precisa ter escrito' do
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
      _card, conversation = build_card_with_exchange(stage: stage, anchor_at: 30.hours.ago, inbound_count: 1)
      chega_por_lista(conversation, 25.hours.ago)

      expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    end
  end

  it 'última mensagem recente demais (dentro do primeiro intervalo) NÃO cria o toque' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    build_card_with_exchange(stage: stage, anchor_at: 1.hour.ago)

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(Crm::FollowUp.count).to eq(0)
  end

  it 'card com state.spent=true NUNCA re-arma, mesmo com exigências de elegibilidade satisfeitas' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    card.update!(metadata: { 'ai' => { 'auto_followup_state' => { 'spent' => true } } })

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.count).to eq(0)
  end

  # LGPD: quem pediu para parar não pode ser re-armado pela varredura seguinte. Sem esta guarda o
  # cancelador marcava opted_out, a cadência morria, e o planner criava um ciclo novo do zero —
  # zerando a própria marca de opt-out. Só o RESET manual do drawer re-arma.
  it 'card com opted_out=true NUNCA re-arma pela varredura' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    card.update!(metadata: { 'ai' => { 'auto_followup_state' => { 'active' => false, 'spent' => false,
                                                                  'opted_out' => true } } })

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.count).to eq(0)
    expect(card.metadata['ai']['auto_followup_state']['opted_out']).to be(true)
  end

  # #1317: a resposta que parou a cadência pode ter sido um SAIR. Enquanto o modelo não decidiu (pendente) ou a decisão
  # falhou, re-armar seria falhar ABERTO na guarda de consentimento.
  it 'decisão de opt-out pendente ou com falha NÃO re-arma o card' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    cards = %w[pendente falhou sem_credencial].map do |decision|
      card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
      card.update!(metadata: { 'ai' => { 'auto_followup_state' => { 'active' => false, 'opted_out' => false,
                                                                    'opt_out_decision' => decision } } })
      card
    end

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(cards.sum { |card| card.reload.follow_ups.count }).to eq(0)
  end

  it 'decisão "nao" do modelo libera o card para um ciclo novo' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    card.update!(metadata: { 'ai' => { 'auto_followup_state' => { 'active' => false, 'opted_out' => false,
                                                                  'opt_out_decision' => 'nao' } } })

    expect(described_class.new(pipeline: pipeline).perform).to eq(1)
  end

  # Guarda de produto: o cliente já disse QUANDO volta (ai_callback com due_at futuro) — não
  # perturbar com a cadência genérica antes desse retorno agendado disparar.
  it 'card com ai_callback ativo e due_at futuro NÃO cria o toque' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, conversation = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    account.crm_follow_ups.create!(
      card: card, conversation: conversation, title: 'Retorno agendado', due_at: 3.days.from_now,
      timezone: 'UTC', automation_mode: :reminder_only, metadata: { 'source' => 'ai_callback' }
    )

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.none? { |fu| fu.metadata['source'] == 'ai_followup' }).to be(true)
  end

  # --- Ataque: shapes adversariais de metadata ---------------------------------------------

  it 'card sem auto_followup_state (metadata["ai"] ausente) é elegível normalmente' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    card.update!(metadata: {})

    expect(described_class.new(pipeline: pipeline).perform).to eq(1)
    expect(card.reload.follow_ups.count).to eq(1)
  end

  # O valor vem de jsonb: um "true" string (backfill, round-trip externo) precisa contar igual ao
  # booleano. Guarda de consentimento falha para o lado FECHADO — com igualdade estrita ela
  # re-armava em silêncio quem pediu para sair.
  it 'opted_out gravado como STRING "true" também bloqueia o re-armamento' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    card.update!(metadata: { 'ai' => { 'auto_followup_state' => { 'active' => false, 'spent' => false,
                                                                  'opted_out' => 'true' } } })

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.count).to eq(0)
  end

  # Multi-tenant: um pipeline pertence a UMA conta (FK); o model enforça isso via
  # linked_records_must_belong_to_account. Prova que a varredura não corre risco de vazamento
  # cross-tenant porque a própria persistência recusa o card antes de chegar ao planner.
  it 'card de OUTRA conta não pode ser anexado ao pipeline de outra conta (guarda no model, não no planner)' do
    account_a, user_a = create_account_and_user
    account_b, user_b = create_account_and_user
    pipeline_a, stage_a = setup_pipeline(account: account_a, user: user_a, config: eligible_config)
    inbox_b = create_crm_whatsapp_api_inbox(account: account_b, members: [user_b])
    contact_b = account_b.contacts.create!(name: 'Lead B', phone_number: '+5511900000000')
    conversation_b = create_crm_conversation(account: account_b, inbox: inbox_b, contact: contact_b, assignee: user_b)

    card = account_b.crm_cards.new(
      pipeline: pipeline_a, stage: stage_a, inbox: inbox_b, contact: contact_b,
      primary_conversation: conversation_b, title: 'Vazamento'
    )

    expect(card).not_to be_valid
    expect(card.errors[:pipeline]).to include('must belong to the same account')
  end

  it 'due_at que cairia fora da janela de quiet_hours é empurrado para dentro dela' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user,
                                     config: { 'enabled' => true, 'intervals_hours' => [20, 72, 168],
                                               'max_touches' => 3, 'quiet_hours' => { 'start' => 8, 'end' => 20 } })
    now = Time.utc(2026, 8, 10, 5, 0, 0)
    # last_inbound 21h antes de `now`: toque 1 cairia às 4h UTC (1h local em America/Sao_Paulo,
    # UTC-3) — dentro da janela silenciosa [0h,8h) — então precisa ser empurrado para 8h local.
    card, = build_card_with_exchange(stage: stage, anchor_at: now - 21.hours, contact_tz: 'America/Sao_Paulo')

    described_class.new(pipeline: pipeline, now: now).perform

    follow_up = card.reload.follow_ups.sole
    expect(follow_up.due_at.utc).to be_within(1.second).of(Time.utc(2026, 8, 10, 11, 0, 0))
  end

  # Exclusão por contato (Automação ou drawer): vale em qualquer funil, mesmo com o card elegível.
  it 'contato com crm_ai_followup_disabled NÃO recebe o toque 1' do
    account, user = create_account_and_user
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, conversation = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    conversation.contact.update!(additional_attributes: { 'crm_ai_followup_disabled' => true })

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.count).to eq(0)
  end

  # #2084: parceiro do mercado ou não é negócio, com a flag, também fica fora do follow-up de IA.
  it 'contato marcado parceiro NÃO recebe o toque 1' do
    account, user = create_account_and_user
    account.enable_features!('contato_relacao')
    pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
    card, conversation = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
    conversation.contact.update!(relacao: :parceiro)

    expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    expect(card.reload.follow_ups.count).to eq(0)
  end

  # Uma mensagem por vez por card (#1589): lembrete de Atender pendente ou enviado há menos de 24 h segura o início.
  describe 'com lembrete de Atender no mesmo card' do
    def lembrete_de_atender(card, conversation, due_at:, enviado_em: nil)
      lembrete = card.account.crm_follow_ups.create!(
        card: card, conversation: conversation, title: 'Andamento', due_at: due_at, timezone: 'UTC',
        automation_mode: :reminder_only, metadata: { 'source' => 'service_reminder', 'kind' => 'progress' }
      )
      return lembrete unless enviado_em

      # rubocop:disable Rails/SkipsModelValidations
      lembrete.update_columns(status: Crm::FollowUp.statuses[:done], completed_at: enviado_em,
                              metadata: lembrete.metadata.merge('sent_message_id' => 1))
      # rubocop:enable Rails/SkipsModelValidations
      lembrete
    end

    def card_elegivel
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
      card, conversation = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
      [pipeline, card, conversation]
    end

    it 'pendente (mesmo vencido, saindo agora) não deixa a cadência começar' do
      pipeline, card, conversation = card_elegivel
      lembrete_de_atender(card, conversation, due_at: 1.minute.ago)

      expect(described_class.new(pipeline: pipeline).perform).to eq(0)
    end

    it 'enviado há menos de 24 h segura; passado o dia, a cadência começa' do
      pipeline, card, conversation = card_elegivel
      lembrete_de_atender(card, conversation, due_at: 20.hours.ago, enviado_em: 20.hours.ago)

      expect(described_class.new(pipeline: pipeline).perform).to eq(0)
      expect(described_class.new(pipeline: pipeline, now: 5.hours.from_now).perform).to eq(1)
    end

    it 'cancelado não segura' do
      pipeline, card, conversation = card_elegivel
      lembrete_de_atender(card, conversation, due_at: 1.hour.from_now).update!(status: :canceled)

      expect(described_class.new(pipeline: pipeline).perform).to eq(1)
    end
  end

  # #2100: a varredura lê o card sem trava; o que muda entre as guardas e a criação da 1ª vez vale (o card é relido sob
  # trava). O write_state regrava o estado inteiro: com o card lido antes, apagava o opted_out gravado no meio.
  describe 'o que muda depois da leitura da varredura' do
    def mudar_no_meio
      allow(Crm::FollowUps::CadenceAnchor).to receive(:new).and_wrap_original do |original, *args|
        yield
        original.call(*args)
      end
    end

    it 'cliente que pediu para sair no meio: nada de 1ª vez, e o opted_out fica' do
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
      card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
      saiu = { 'ai' => { 'auto_followup_state' => { 'active' => false, 'opted_out' => true } } }
      mudar_no_meio { Crm::Card.where(id: card.id).update_all(metadata: saiu) } # rubocop:disable Rails/SkipsModelValidations

      expect(described_class.new(pipeline: pipeline).perform).to eq(0)
      expect(Crm::FollowUp.where(card: card)).to be_empty
      expect(card.reload.metadata.dig('ai', 'auto_followup_state', 'opted_out')).to be(true)
    end

    it 'funil arquivado no meio ("Guardar junto"): nada de 1ª vez' do
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config)
      card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
      mudar_no_meio { Crm::Pipeline.where(id: pipeline.id).update_all(status: Crm::Pipeline.statuses[:archived]) } # rubocop:disable Rails/SkipsModelValidations

      expect(described_class.new(pipeline: pipeline).perform).to eq(0)
      expect(Crm::FollowUp.where(card: card)).to be_empty
    end
  end

  # Em grupo do WhatsApp a IA não escreve (#3337).
  describe 'conversa de grupo' do
    def planejar_com(chat_id, config = {})
      account, user = create_account_and_user
      pipeline, stage = setup_pipeline(account: account, user: user, config: eligible_config(config))
      card, = build_card_with_exchange(stage: stage, anchor_at: 21.hours.ago)
      card.contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
      described_class.new(pipeline: pipeline).perform
    end

    it 'não começa a cadência no grupo e começa na conversa individual' do
      expect(planejar_com('120363000000000000@g.us')).to eq(0)
      expect(Crm::FollowUp.count).to eq(0)
      expect(planejar_com('5511999999999@c.us')).to eq(1)
    end

    it 'no grupo, o modo que só avisa a equipe começa como antes' do
      expect(planejar_com('120363000000000000@g.us', 'mode' => 'ai_reminder')).to eq(1)
    end
  end
end
