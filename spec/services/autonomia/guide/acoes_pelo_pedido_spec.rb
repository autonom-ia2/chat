require 'rails_helper'

# #4085: o Guia só pede o toque no pedido que sai agora para muita gente, gasta fora ou perde o que o desfazer não traz.
# Ajuste que a pessoa pediu e que dá para desligar ele faz na hora, com o Desfazer.
RSpec.describe Autonomia::Guide::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create_crm_inbox(account: conta) }

  def pede_toque?(acao, corpo = {}, **caminho)
    !described_class.new(account: conta, user: admin).desfazivel?(acao, { caminho: caminho, corpo: corpo })
  end

  # Pelo mesmo caminho do turno do Guia: `Contexto#executar` recusa o que precisa de confirmação.
  def na_hora!(acao, corpo = {}, **caminho)
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    resultado = guia.executar(acao, { descricao: 'Pronto.', caminho: caminho, corpo: corpo })
    expect(resultado.ok).to be(true), resultado.mensagem
    guia.execucao
  end

  def desfazer!(execucao) = Autonomia::Guide::Desfazer.new(execucao: execucao.reload, user: admin).perform

  describe 'a resolução automática' do
    def parada_ha!(tempo, **colunas)
      create(:conversation, account: conta).tap do |conversa|
        conversa.update_columns(last_activity_at: tempo.ago, **colunas) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    it 'sem conversa vencida, segue na hora', :aggregate_failures do
      parada_ha!(5.minutes)

      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60 })).to be(false)
      expect(pede_toque?('PATCH conta', { name: 'Corretora Nova' })).to be(false)
    end

    it 'confirma o prazo que fecha agora conversas paradas; o que não alcança nenhuma segue na hora', :aggregate_failures do
      parada_ha!(2.days)

      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60 })).to be(true)
      expect(pede_toque?('PATCH conta', { auto_resolve_after: 10_080 })).to be(false)
      expect(pede_toque?('PATCH conta', { auto_resolve_after: nil })).to be(false)
    end

    it 'as que o prazo de hoje já fecharia não contam', :aggregate_failures do
      parada_ha!(2.days)
      conta.update!(auto_resolve_after: 60)

      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60 })).to be(false)
      expect(pede_toque?('PATCH conta', { auto_resolve_after: 120 })).to be(false)
    end

    it 'olha também quem espera resposta da equipe', :aggregate_failures do
      parada_ha!(2.days, waiting_since: 2.days.ago)

      expect(pede_toque?('PATCH conta', { auto_resolve_after: 60, auto_resolve_ignore_waiting: true })).to be(false)
      conta.update!(auto_resolve_after: 60, auto_resolve_ignore_waiting: true)
      expect(pede_toque?('PATCH conta', { auto_resolve_ignore_waiting: false })).to be(true)
    end

    # O Guia reaproveita a conta entre os passos, e o painel grava em outra instância dela.
    it 'vê o prazo que um passo anterior do mesmo turno ligou' do
      parada_ha!(2.days, waiting_since: 2.days.ago)
      conta.auto_resolve_after # a instância do turno já leu os ajustes
      Account.find(conta.id).update!(auto_resolve_after: 60, auto_resolve_ignore_waiting: true)

      expect(pede_toque?('PATCH conta', { auto_resolve_ignore_waiting: false })).to be(true)
    end

    # A regra roda antes da conferência do corpo: não pode estourar com um valor de outro tipo.
    it 'não estoura com valor de outro tipo', :aggregate_failures do
      expect(pede_toque?('PATCH conta', { auto_resolve_after: true })).to be(false)
      expect(pede_toque?('POST crm/cards/bulk', { ids: [1], action_name: 'move', payload: { stage_id: { id: 1 } } })).to be(false)
    end
  end

  describe 'o ajuste que dá para desligar segue na hora, e o Desfazer volta' do
    around do |exemplo|
      with_modified_env(CRM_KANBAN_ENABLED: 'true', CRM_AI_ENABLED: 'true', AUTONOMIA_AGENTS_ENABLED: 'true') { exemplo.run }
    end

    it 'a saudação, a ausência, a pesquisa e a coleta de e-mail da caixa', :aggregate_failures do
      site = create(:inbox, account: conta, enable_email_collect: false)
      caixa.update!(greeting_enabled: false, greeting_message: 'Oi!')

      expect(pede_toque?('PATCH inboxes/:id', { working_hours_enabled: true, out_of_office_message: 'Voltamos às 9h' }, id: caixa.id)).to be(false)
      expect(pede_toque?('PATCH inboxes/:id', { csat_survey_enabled: true }, id: caixa.id)).to be(false)
      expect(pede_toque?('PATCH inboxes/:id', { enable_email_collect: true }, id: site.id)).to be(false)

      execucao = na_hora!('PATCH inboxes/:id', { greeting_enabled: true }, id: caixa.id)
      expect(caixa.reload.greeting_enabled).to be(true)

      desfazer!(execucao)
      expect(caixa.reload.greeting_enabled).to be(false)
    end

    it 'a tradução automática', :aggregate_failures do
      execucao = na_hora!('PATCH conta', { auto_translate: true })
      expect(conta.reload.auto_translate).to be(true)

      desfazer!(execucao)
      expect(conta.reload.auto_translate).to be_blank
    end

    it 'o agente de IA que começa a atender uma caixa', :aggregate_failures do
      ligar_agentes_ia!(conta)
      agente = criar_agente_ia(conta, 'Bia').tap { |bia| bia.update!(enabled: false) }
      vinculos = Autonomia::Agents::AgentInbox.kept.where(inbox_id: caixa.id)

      execucao = na_hora!('POST autonomia/agents/:agent_id/channels', { inbox_id: caixa.id, ativar: true }, agent_id: agente.id)
      expect(vinculos.pluck(:autonomia_agent_id)).to eq([agente.id])
      expect(agente.reload.enabled).to be(true)

      desfazer!(execucao)
      expect(vinculos.exists?).to be(false)
      expect(agente.reload.enabled).to be(false)
    end

    it 'ligar o agente, a voz dele, mudar onde ele atende e passar uma conversa para ele', :aggregate_failures do
      agente = criar_agente_ia(conta, 'Bia')
      agente_na_caixa!(agente, caixa)
      outra = create_crm_inbox(account: conta, name: 'Outra')

      expect(pede_toque?('PATCH autonomia/agents/:id', { enabled: true }, id: agente.id)).to be(false)
      expect(pede_toque?('PATCH autonomia/agents/:id', { agent: { config: { calls: { inbound: true } } } }, id: agente.id)).to be(false)
      expect(pede_toque?('PUT autonomia/agents/:agent_id/onde_atende', { primeiro_inbox_id: outra.id }, agent_id: agente.id)).to be(false)
      expect(pede_toque?('POST conversations/:conversation_id/passar_para', { destino: { tipo: 'ia', id: agente.id } }, conversation_id: 1))
        .to be(false)
    end

    it 'o retorno automático do funil e os lembretes', :aggregate_failures do
      funil = create_crm_pipeline(account: conta, user: admin).first
      antes = funil.reload.metadata
      ligado = { ai_settings: { auto_followup: { enabled: true, mode: 'auto_send' } } }

      execucao = na_hora!('PATCH crm/pipelines/:pipeline_id/ai_settings', ligado, pipeline_id: funil.id)
      expect(funil.reload.metadata.dig('ai', 'auto_followup', 'enabled')).to be(true)

      desfazer!(execucao)
      expect(funil.reload.metadata).to eq(antes)
      expect(pede_toque?('PATCH crm/pipelines/:id', { pipeline: { template: 'COBRANCA' } }, id: funil.id)).to be(false)
    end

    it 'o retorno do card que recomeça', :aggregate_failures do
      funil, etapa = create_crm_pipeline(account: conta, user: admin)
      card = conta.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Onix', currency: 'BRL',
                                     metadata: { 'ai' => { 'auto_followup_state' => { 'spent' => true, 'touch' => 3 } } })

      execucao = na_hora!('POST crm/cards/:id/reset_auto_followup', {}, id: card.id)
      expect(card.reload.metadata.dig('ai', 'auto_followup_state', 'spent')).to be(false)

      desfazer!(execucao)
      expect(card.reload.metadata.dig('ai', 'auto_followup_state')).to include('spent' => true, 'touch' => 3)
    end

    it 'para quem uma automação ligada age', :aggregate_failures do
      regra = create(:automation_rule, account: conta, active: true, actions: [{ 'action_name' => 'send_message', 'action_params' => ['Oi!'] }])
      condicoes = [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'], query_operator: nil }]

      execucao = na_hora!('PATCH automation_rules/:id', { conditions: condicoes }, id: regra.id)
      expect(regra.reload.conditions.first['values']).to eq(['open'])

      desfazer!(execucao)
      expect(regra.reload.conditions.first['values']).to eq(['resolved'])
    end

    it 'ligar a automação gravada que manda mensagem: o Guia ouve que precisa contar o que ela manda', :aggregate_failures do
      regra = create(:automation_rule, account: conta, active: false, actions: [{ 'action_name' => 'send_message', 'action_params' => ['Oi!'] }])
      guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
      ligar = -> { guia.executar('PATCH automation_rules/:id', { descricao: 'Ligada.', caminho: { id: regra.id }, corpo: { active: true } }) }

      expect(ligar.call).to have_attributes(ok: true, aviso: Autonomia::Guide::LigaComEnvio::AVISO)
      expect(regra.reload.active).to be(true)
      expect(ligar.call.aviso).to be_nil # já estava ligada

      desfazer!(guia.execucao)
      expect(regra.reload.active).to be(false)
    end

    it 'ligar a automação da etapa que manda mensagem', :aggregate_failures do
      funil, etapa = create_crm_pipeline(account: conta, user: admin)
      automacao = conta.crm_stage_automations.create!(pipeline: funil, stage: etapa, name: 'Boas-vindas', trigger_event: :on_enter,
                                                      enabled: false, created_by: admin)
      automacao.steps.create!(account: conta, position: 0, delay_seconds: 0, action_type: :create_follow_up,
                              action_config: { title: 'Oi', automation_mode: 'auto_send_message', metadata: { message_body: 'Oi!' } })

      execucao = na_hora!('PATCH crm/stage_automations/:id', { enabled: true }, id: automacao.id)
      expect(automacao.reload.enabled).to be(true)

      desfazer!(execucao)
      expect(automacao.reload.enabled).to be(false)
    end

    it 'retomar ou desfazer a tarefa longa e responder a aprovação: a pessoa já decidiu', :aggregate_failures do
      expect(pede_toque?('POST autonomia/tarefas/:id/retomar', {}, id: 1)).to be(false)
      expect(pede_toque?('POST autonomia/tarefas/:id/desfazer', {}, id: 1)).to be(false)
      expect(pede_toque?('POST autonomia/tarefas/:id/comecar', {}, id: 1)).to be(true) # em lote, um toque
      expect(pede_toque?('POST autonomia/aprovacoes/:id/responder', { aprovado: true }, id: 1)).to be(false)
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

    it 'apaga na hora o link com cliques; só confirma quando são mais do que o desfazer guarda', :aggregate_failures do
      link = create(:ctwa_tracked_link, account: conta)
      create(:ctwa_tracked_link_click, account: conta, tracked_link: link)
      apagar = -> { pede_toque?('DELETE ctwa_tracked_links/:id', {}, id: link.id) }

      expect(apagar.call).to be(false)
      stub_const('Autonomia::Guide::Diario::Pendurados::MAXIMO', 0)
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
end
