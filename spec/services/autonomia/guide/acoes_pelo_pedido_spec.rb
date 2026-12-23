require 'rails_helper'

# #4085: a mesma ação às vezes tem desfazer e às vezes não. O Guia só pede o toque no pedido que gasta fora, fala com
# cliente ou não volta; o resto ele faz na hora.
RSpec.describe Autonomia::Guide::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create_crm_inbox(account: conta) }

  def pede_toque?(acao, corpo = {}, **caminho)
    !described_class.new(account: conta, user: admin).desfazivel?(acao, { caminho: caminho, corpo: corpo })
  end

  describe 'a conta e a caixa' do
    it 'confirma ligar a resolução automática ou a tradução, e não mudar o nome', :aggregate_failures do
      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60 })).to be(true)
      expect(pede_toque?('PATCH conta', { auto_translate: true })).to be(true)
      expect(pede_toque?('PATCH conta', { name: 'Corretora Nova' })).to be(false)

      conta.update!(auto_resolve_after: 60)
      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60 })).to be(false)
      expect(pede_toque?('PATCH conta', { auto_resolve_after: nil })).to be(false)
    end

    it 'confirma ligar o que a caixa manda sozinha; desligar e renomear seguem direto', :aggregate_failures do
      caixa.update!(greeting_enabled: false, greeting_message: 'Oi!', csat_survey_enabled: false)

      expect(pede_toque?('PATCH inboxes/:id', { greeting_enabled: true }, id: caixa.id)).to be(true)
      expect(pede_toque?('PATCH inboxes/:id', { csat_survey_enabled: true }, id: caixa.id)).to be(true)
      expect(pede_toque?('PATCH inboxes/:id', { name: 'Sinistros' }, id: caixa.id)).to be(false)

      caixa.update!(greeting_enabled: true)
      expect(pede_toque?('PATCH inboxes/:id', { greeting_enabled: true, name: 'Sinistros' }, id: caixa.id)).to be(false)
      expect(pede_toque?('PATCH inboxes/:id', { greeting_enabled: false }, id: caixa.id)).to be(false)
    end

    it 'confirma o horário de atendimento só quando há mensagem de ausência para mandar', :aggregate_failures do
      caixa.update!(working_hours_enabled: false, out_of_office_message: nil)

      expect(pede_toque?('PATCH inboxes/:id', { working_hours_enabled: true }, id: caixa.id)).to be(false)
      expect(pede_toque?('PATCH inboxes/:id', { working_hours_enabled: true, out_of_office_message: 'Voltamos às 9h' }, id: caixa.id))
        .to be(true)
    end

    # A chave já ligada não manda sem texto: escrever o texto é o que põe a caixa para falar.
    it 'confirma escrever o texto que faltava; trocar o que já saía segue direto', :aggregate_failures do
      caixa.update!(greeting_enabled: true, greeting_message: nil, working_hours_enabled: true, out_of_office_message: 'Voltamos às 9h')

      expect(pede_toque?('PATCH inboxes/:id', { greeting_message: 'Oi!' }, id: caixa.id)).to be(true)
      expect(pede_toque?('PATCH inboxes/:id', { out_of_office_message: 'Voltamos às 10h' }, id: caixa.id)).to be(false)
    end

    it 'confirma ligar a coleta de e-mail no chat do site; nas outras caixas ela não manda nada', :aggregate_failures do
      site = create(:inbox, account: conta, enable_email_collect: false)
      caixa.update!(enable_email_collect: false)

      expect(pede_toque?('PATCH inboxes/:id', { enable_email_collect: true }, id: site.id)).to be(true)
      expect(pede_toque?('PATCH inboxes/:id', { enable_email_collect: true }, id: caixa.id)).to be(false)
    end

    # A regra roda antes da conferência do corpo: não pode estourar com um valor de outro tipo.
    it 'não estoura com valor de outro tipo', :aggregate_failures do
      expect(pede_toque?('PATCH conta', { auto_resolve_after: true })).to be(false)
      expect(pede_toque?('POST crm/cards/bulk', { ids: [1], action_name: 'move', payload: { stage_id: { id: 1 } } })).to be(false)
    end
  end

  it 'confirma a campanha que sairia agora: hora vazia ou próxima; adiar segue direto', :aggregate_failures do
    campanha = create(:campaign, account: conta, inbox: create(:channel_sms, account: conta).inbox, scheduled_at: 1.day.from_now)
    pede = ->(corpo) { pede_toque?('PATCH campaigns/:id', { campaign: corpo }, id: campanha.display_id) }

    expect(pede.call({ scheduled_at: nil })).to be(true)
    expect(pede.call({ scheduled_at: 1.minute.from_now.iso8601 })).to be(true)
    expect(pede.call({ scheduled_at: 2.days.from_now.iso8601 })).to be(false)
    expect(pede.call({ title: 'Parcela' })).to be(false)
  end

  describe 'o agente de IA' do
    let(:agente) do
      Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'custom', status: :active, enabled: false,
                                       instruction: 'Atenda.', config: { 'with_knowledge' => false })
    end

    def na_caixa!
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: caixa, account: conta, papel: 'porta',
                                            agent_bot: create(:agent_bot, account: conta))
    end

    it 'confirma ligar o agente que está numa caixa; sem caixa, ou só renomeando, segue direto', :aggregate_failures do
      expect(pede_toque?('PATCH autonomia/agents/:id', { enabled: true }, id: agente.id)).to be(false)

      na_caixa!
      expect(pede_toque?('PATCH autonomia/agents/:id', { enabled: true }, id: agente.id)).to be(true)
      expect(pede_toque?('PATCH autonomia/agents/:id', { name: 'Ana' }, id: agente.id)).to be(false)

      agente.update!(enabled: true)
      expect(pede_toque?('PATCH autonomia/agents/:id', { enabled: true, name: 'Ana' }, id: agente.id)).to be(false)
      expect(pede_toque?('PATCH autonomia/agents/:id', { enabled: false }, id: agente.id)).to be(false)
    end

    it 'confirma pôr o agente numa caixa nova; deixar as que já tem segue direto', :aggregate_failures do
      na_caixa!
      outra = create_crm_inbox(account: conta, name: 'Outra')

      expect(pede_toque?('PUT autonomia/agents/:agent_id/onde_atende', { primeiro_inbox_id: outra.id }, agent_id: agente.id)).to be(true)
      expect(pede_toque?('PUT autonomia/agents/:agent_id/onde_atende', { primeiro_inbox_id: caixa.id }, agent_id: agente.id)).to be(false)
    end

    it 'confirma quando a caixa em que ele era só área passa a ser atendida por ele primeiro' do
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: caixa, account: conta, papel: 'area',
                                            agent_bot: create(:agent_bot, account: conta))

      expect(pede_toque?('PUT autonomia/agents/:agent_id/onde_atende', { primeiro_inbox_id: caixa.id }, agent_id: agente.id)).to be(true)
    end

    it 'confirma ligar as ligações do agente que já atende; mudar só a saudação segue direto', :aggregate_failures do
      na_caixa!
      agente.update!(enabled: true)
      pede = ->(calls) { pede_toque?('PATCH autonomia/agents/:id', { agent: { config: { calls: calls } } }, id: agente.id) }

      expect(pede.call({ inbound: true })).to be(true)
      expect(pede.call({ inbound: false })).to be(false)

      agente.update!(config: agente.config.merge('calls' => { 'inbound' => true }))
      expect(pede.call({ inbound: true, greeting: 'Oi!' })).to be(false)
      expect(pede.call({ inbound: true, escreve_depois: true })).to be(true)

      nunca = { 'business_hours' => 'never', 'outside' => 'never' }
      agente.update!(config: agente.config.merge('calls' => { 'inbound' => true, 'answer' => nunca }))
      expect(pede.call({ inbound: true, answer: { business_hours: 'now', outside: 'never' } })).to be(true)
      expect(pede.call({ inbound: true, answer: nunca, greeting: 'Oi!' })).to be(false)
    end

    it 'confirma passar a conversa para a IA, e não para uma pessoa', :aggregate_failures do
      expect(pede_toque?('POST conversations/:conversation_id/passar_para', { destino: { tipo: 'ia', id: agente.id } }, conversation_id: 1))
        .to be(true)
      expect(pede_toque?('POST conversations/:conversation_id/passar_para', { destino: { tipo: 'pessoa', id: admin.id } }, conversation_id: 1))
        .to be(false)
    end
  end

  it 'confirma ligar a IA nos comentários de um post; pausar, e ajustar o que já responde, segue direto', :aggregate_failures do
    acao = 'PUT seus_posts/posts/:post_id/cuidado'
    cuidado = create(:crm_meta_ads_comment_care, account: conta, status: 'paused')

    expect(pede_toque?(acao, { status: 'on' }, post_id: cuidado.target_id)).to be(true)
    expect(pede_toque?(acao, { status: 'paused' }, post_id: cuidado.target_id)).to be(false)

    cuidado.update!(status: 'on')
    expect(pede_toque?(acao, { status: 'on' }, post_id: cuidado.target_id)).to be(false)
  end

  describe 'o CRM' do
    let(:funil_e_etapa) { create_crm_pipeline(account: conta, user: admin) }
    let(:funil) { funil_e_etapa.first }
    let(:etapa) { funil_e_etapa.last }
    let(:proposta) { create_crm_stage(account: conta, pipeline: funil, name: 'Proposta') }
    let(:card) { conta.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Onix', currency: 'BRL') }

    around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

    def automacao(modo)
      ligada = conta.crm_stage_automations.create!(pipeline: funil, stage: proposta, name: 'Boas-vindas', trigger_event: :on_enter,
                                                   created_by: admin)
      ligada.steps.create!(account: conta, position: 0, delay_seconds: 0, action_type: :create_follow_up,
                           action_config: { title: 'Mandar a proposta', automation_mode: modo, metadata: { message_body: 'Oi!' } })
    end

    def mover_em_lote? = pede_toque?('POST crm/cards/bulk', { ids: [card.id], action_name: 'move', payload: { stage_id: proposta.id } })

    it 'confirma o lote que leva cards a uma etapa que manda mensagem', :aggregate_failures do
      expect(mover_em_lote?).to be(false)

      automacao('auto_send_message')
      expect(mover_em_lote?).to be(true)
      expect(pede_toque?('POST crm/cards/bulk', { ids: [card.id], action_name: 'assign', payload: { owner_id: admin.id } })).to be(false)
      # Um card só segue na hora, como arrastar no quadro.
      expect(pede_toque?('POST crm/cards/:id/move', { stage_id: proposta.id }, id: card.id)).to be(false)
    end

    it 'não confirma o lote quando a automação da etapa só lembra a equipe' do
      automacao('reminder_only')

      expect(mover_em_lote?).to be(false)
    end

    it 'confirma ligar o retorno automático que escreve ao cliente; o que só lembra segue direto', :aggregate_failures do
      acao = 'PATCH crm/pipelines/:pipeline_id/ai_settings'

      expect(pede_toque?(acao, { ai_settings: { auto_followup: { enabled: true, mode: 'auto_send' } } }, pipeline_id: funil.id)).to be(true)
      expect(pede_toque?(acao, { ai_settings: { auto_followup: { enabled: true, mode: 'ai_reminder' } } }, pipeline_id: funil.id)).to be(false)
      expect(pede_toque?(acao, { ai_settings: { callback_mode: 'message' } }, pipeline_id: funil.id)).to be(true)
      expect(pede_toque?(acao, { ai_settings: { stale_hours: 48 } }, pipeline_id: funil.id)).to be(false)
    end

    # O modelo de cobrança liga os lembretes ao cliente. No funil que acabou de nascer não há ninguém para lembrar.
    it 'confirma o modelo que liga lembretes num funil que já existe; criar o funil com ele segue direto', :aggregate_failures do
      funil.update!(counts_as_sale: false)

      expect(pede_toque?('PATCH crm/pipelines/:id', { pipeline: { template: 'COBRANCA' } }, id: funil.id)).to be(true)
      expect(pede_toque?('PATCH crm/pipelines/:id', { pipeline: { name: 'Cobrança' } }, id: funil.id)).to be(false)
      expect(pede_toque?('POST crm/pipelines', { pipeline: { name: 'Cobrança', template: 'COBRANCA', counts_as_sale: false } })).to be(false)
    end

    it 'confirma o retorno combinado que escreve, também quando vem no metadata; e o aviso de venda à Meta', :aggregate_failures do
      acao = 'PATCH crm/pipelines/:id'

      expect(pede_toque?(acao, { pipeline: { metadata: { ai: { callback_mode: 'message' } } } }, id: funil.id)).to be(true)
      expect(pede_toque?(acao, { pipeline: { meta_sync: { enabled: true, events: { won: true } } } }, id: funil.id)).to be(true)
      expect(pede_toque?(acao, { pipeline: { meta_sync: { enabled: false } } }, id: funil.id)).to be(false)
    end

    it 'confirma o envio marcado para agora; o de amanhã o desfazer cancela antes', :aggregate_failures do
      envio = ->(quando, modo) { { follow_up: { title: 'Oi', automation_mode: modo, due_at: quando.iso8601, card_id: card.id } } }

      expect(pede_toque?('POST crm/follow_ups', envio.call(1.minute.from_now, 'auto_send_message'))).to be(true)
      expect(pede_toque?('POST crm/follow_ups', envio.call(1.day.from_now, 'auto_send_message'))).to be(false)
      expect(pede_toque?('POST crm/follow_ups', envio.call(1.minute.from_now, 'reminder_only'))).to be(false)
    end

    it 'confirma excluir a etapa que tem cards; a vazia segue direto', :aggregate_failures do
      excluir = -> { pede_toque?('DELETE crm/stages/:id', { target_stage_id: proposta.id }, id: etapa.id) }

      expect(excluir.call).to be(false)
      card
      expect(excluir.call).to be(true)
    end
  end

  describe 'o que já tem conteúdo dentro' do
    it 'confirma apagar a campanha de e-mail com destinatários; a vazia segue direto', :aggregate_failures do
      campanha = create(:email_campaign, account: conta)
      apagar = -> { pede_toque?('DELETE email_campaigns/campaigns/:id', {}, id: campanha.id) }

      expect(apagar.call).to be(false)
      create(:email_campaign_recipient, email_campaign: campanha)
      expect(apagar.call).to be(true)
    end

    it 'confirma apagar o Decisor que já decidiu; o novo segue direto', :aggregate_failures do
      decisor = create(:autonomia_decisor, account: conta)
      apagar = -> { pede_toque?('DELETE autonomia/decisores/:id', {}, id: decisor.id) }

      expect(apagar.call).to be(false)
      create(:autonomia_decisor_decisao, decisor: decisor)
      expect(apagar.call).to be(true)
    end

    it 'confirma traduzir por cima do que já foi traduzido', :aggregate_failures do
      acao = 'POST portals/:portal_id/articles/bulk_actions/translate'

      expect(pede_toque?(acao, { ids: [1], locale: 'en', force: true }, portal_id: 'ajuda')).to be(true)
      expect(pede_toque?(acao, { ids: [1], locale: 'en' }, portal_id: 'ajuda')).to be(false)
    end

    it 'confirma apagar a mensagem com anexo; a de texto, que só some do painel, segue direto', :aggregate_failures do
      conversa = create(:conversation, account: conta)
      texto = create(:message, conversation: conversa, account: conta, inbox: conversa.inbox)
      com_foto = create(:message, :with_attachment, conversation: conversa, account: conta, inbox: conversa.inbox)
      apagar = lambda do |mensagem|
        pede_toque?('DELETE conversations/:conversation_id/messages/:id', {}, conversation_id: conversa.display_id, id: mensagem.id)
      end

      expect(apagar.call(texto)).to be(false)
      expect(apagar.call(com_foto)).to be(true)
    end
  end

  # O registro de outra conta não decide nada aqui: a plataforma responde 404 ao executar.
  it 'não olha o registro de outra conta' do
    campanha = create(:email_campaign_recipient).email_campaign

    expect(pede_toque?('DELETE email_campaigns/campaigns/:id', {}, id: campanha.id)).to be(false)
  end

  it 'mudar para quem a regra ligada manda mensagem pede confirmação; renomeá-la não', :aggregate_failures do
    regra = create(:automation_rule, account: conta, active: true, actions: [{ 'action_name' => 'send_message', 'action_params' => ['Oi!'] }])
    condicoes = [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'], query_operator: nil }]

    expect(pede_toque?('PATCH automation_rules/:id', { conditions: condicoes }, id: regra.id)).to be(true)
    expect(pede_toque?('PATCH automation_rules/:id', { name: 'Outro nome' }, id: regra.id)).to be(false)
    expect(pede_toque?('PATCH automation_rules/:id', { active: false, conditions: condicoes }, id: regra.id)).to be(false)
  end
end
