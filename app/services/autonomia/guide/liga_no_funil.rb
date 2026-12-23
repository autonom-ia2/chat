# Pedidos do CRM que fazem mensagem sair sozinha para o cliente (#4085): ligar o retorno automático ou os lembretes do
# funil, avisar a Meta ou o Google das vendas, agendar um envio para agora, e mover vários cards de uma vez para uma
# etapa que manda mensagem. Mover um card só segue na hora, como arrastar no quadro: a automação é da conta, que a ligou.
class Autonomia::Guide::LigaNoFunil < Autonomia::Guide::RegraDoPedido
  REGRAS = {
    'POST crm/pipelines' => :funil_fala?,
    **ao_editar('crm/pipelines/:id', :funil_fala?),
    **ao_editar('crm/pipelines/:pipeline_id/ai_settings', :ajuste_faz_falar?),
    'POST crm/follow_ups' => :envio_agora?,
    **ao_editar('crm/follow_ups/:id', :envio_passa_para_agora?),
    'POST crm/follow_ups/:id/reschedule' => :envio_remarcado_para_agora?,
    'POST crm/cards/bulk' => :lote_manda_mensagem?
  }.freeze
  CONFIG = ::Crm::Ai::Config
  SO_LEMBRA = 'ai_reminder'.freeze
  FALA_NO_RETORNO = %w[message both].freeze
  AVISOS_DE_VENDA = %w[meta_sync google_sync].freeze
  ENVIO = ['auto_send_message', ::Crm::FollowUp.automation_modes['auto_send_message'].to_s].freeze
  ETAPA = 'PATCH crm/stage_automations/:id'.freeze

  def funil_fala?
    guardado = hash(valores['metadata'])
    ia = hash(guardado['ai'])
    liga_retorno?(ia['auto_followup']) || liga_lembretes?(ia['service_reminders']) ||
      AVISOS_DE_VENDA.any? { |aviso| liga_aviso?(aviso, hash(valores[aviso] || guardado[aviso])) }
  end

  def ajuste_faz_falar?
    liga_retorno?(valores['auto_followup']) || liga_lembretes?(valores['service_reminders']) || liga_combinado?
  end

  def envio_agora? = agora?(valores['automation_mode'], valores['due_at'])

  def envio_passa_para_agora?
    atual = follow_up
    return false if atual.nil? || !valores.keys.intersect?(%w[automation_mode due_at])

    agora?(valores.fetch('automation_mode', atual.automation_mode), valores.fetch('due_at', atual.due_at))
  end

  def envio_remarcado_para_agora?
    atual = follow_up
    atual.present? && ::Crm::FollowUps::CallbackFallback.automatic_send?(atual) && em_breve?(valores['due_at'])
  end

  # As automações que rodam no movimento (`StageAutomations::Runner`): as de saída de onde os cards estão e as de
  # entrada na etapa de destino.
  def lote_manda_mensagem?
    return false unless (valores['action_name'].presence || valores['bulk_action']) == 'move'

    destino = valores['stage_id'].to_i
    saindo = account.crm_cards.where(id: Array(valores['ids'])).where.not(stage_id: destino).distinct.pluck(:stage_id)
    ligadas = account.crm_stage_automations.enabled.includes(:steps)
    ligadas.on_enter.where(stage_id: destino).or(ligadas.on_exit.where(stage_id: saindo)).any? { |automacao| manda?(automacao) }
  end

  private

  def hash(valor) = valor.is_a?(Hash) ? valor.stringify_keys : {}
  def follow_up = account.crm_follow_ups.find_by(id: caminho[:id])
  def agora?(modo, quando) = ENVIO.include?(modo.to_s) && em_breve?(quando)

  def funil
    @funil ||= account.crm_pipelines.find_by(id: caminho[:id] || caminho[:pipeline_id]) || ::Crm::Pipeline.new(metadata: {})
  end

  def liga_retorno?(pedido)
    atual = CONFIG.auto_followup_settings(funil)
    pedido.is_a?(Hash) && escreve_sozinho?(atual.merge(pedido)) && !escreve_sozinho?(atual)
  end

  def escreve_sozinho?(retorno) = ligado?(retorno['enabled']) && retorno['mode'] != SO_LEMBRA

  def liga_lembretes?(pedido)
    pedidos = hash(pedido)
    atuais = CONFIG.service_reminders_settings(funil)
    CONFIG::SERVICE_REMINDER_KINDS.any? { |lembrete| ligado?(pedidos[lembrete]) && !atuais[lembrete] }
  end

  # "Me chama amanhã": o retorno combinado que a própria plataforma manda.
  def liga_combinado?
    ligado = CONFIG.pipeline_callback_enabled?(funil)
    modo = CONFIG.pipeline_callback_mode(funil)
    pedido = [valores.key?('callback_enabled') ? ligado?(valores['callback_enabled']) : ligado, valores.fetch('callback_mode', modo)]
    combinado_fala?(*pedido) && !combinado_fala?(ligado, modo)
  end

  def combinado_fala?(ligado, modo) = ligado && FALA_NO_RETORNO.include?(modo)
  def liga_aviso?(aviso, pedido) = ligado?(pedido['enabled']) && !ligado?(funil.metadata.to_h.dig(aviso, 'enabled'))

  # Pelo mesmo esquema que marca o envio no corpo (`x-sem-volta`), com os passos gravados.
  def manda?(automacao)
    passos = automacao.steps.map { |passo| passo.attributes.slice('action_type', 'action_config') }
    ::Autonomia::Guide::Formatos::Conferencia.new(ETAPA, { 'steps' => passos }, conta: account).sem_volta?
  end
end
