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
    passa_a_falar?(funil, funil_pedido) || AVISOS_DE_VENDA.any? { |aviso| avisa?(funil_pedido, aviso) && !avisa?(funil, aviso) }
  end

  def ajuste_faz_falar? = passa_a_falar?(funil, funil_com_ajuste)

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

    destino = numero(valores['stage_id'])
    return false if destino.nil?

    saindo = account.crm_cards.where(id: Array(valores['ids'])).where.not(stage_id: destino).distinct.pluck(:stage_id)
    ligadas = account.crm_stage_automations.enabled.includes(:steps)
    ligadas.on_enter.where(stage_id: destino).or(ligadas.on_exit.where(stage_id: saindo)).any? { |automacao| manda?(automacao) }
  end

  private

  def mapa(valor) = valor.is_a?(Hash) ? valor.stringify_keys : {}
  def follow_up = account.crm_follow_ups.find_by(id: caminho[:id])
  def agora?(modo, quando) = ENVIO.include?(modo.to_s) && em_breve?(quando)

  # O funil novo nasce sem card: o que o modelo dele já traz ligado não fala com ninguém ainda, e não conta.
  def funil
    @funil ||= account.crm_pipelines.find_by(id: caminho[:id] || caminho[:pipeline_id]) ||
               ::Crm::Pipeline.new(counts_as_sale: ligado?(valores.fetch('counts_as_sale', true)), metadata: modelo_pedido)
  end

  # Como o funil fica depois do pedido (`PipelinesController`): o metadata que vem troca o gravado, e o modelo e os
  # avisos de venda entram por cima.
  def funil_pedido
    @funil_pedido ||= funil.dup.tap do |novo|
      novo.counts_as_sale = ligado?(valores['counts_as_sale']) if valores.key?('counts_as_sale')
      novo.metadata = (valores.key?('metadata') ? mapa(valores['metadata']) : funil.metadata.to_h)
                      .merge(modelo_pedido, valores.slice(*AVISOS_DE_VENDA).compact)
    end
  end

  def modelo_pedido = ::Crm::Pipeline::TEMPLATES.include?(valores['template']) ? { 'template' => valores['template'] } : {}

  # Os ajustes chegam em parte (`Crm::Ai::SettingsUpdater`): o que não vem fica como está.
  def funil_com_ajuste
    atual = CONFIG.pipeline_ai_settings(funil).to_h
    novos = valores.slice('enabled', 'callback_enabled').transform_values { |valor| ligado?(valor) }.merge(valores.slice('callback_mode'))
    partes = %w[auto_followup service_reminders].index_with { |parte| mapa(atual[parte]).merge(mapa(valores[parte])) }
    funil.dup.tap { |novo| novo.metadata = funil.metadata.to_h.merge('ai' => atual.merge(novos, partes)) }
  end

  def passa_a_falar?(antes, depois)
    (retorno_escreve?(depois) && !retorno_escreve?(antes)) || (combinado_fala?(depois) && !combinado_fala?(antes)) ||
      (lembretes(depois) - lembretes(antes)).any?
  end

  def retorno_escreve?(do_funil)
    retorno = CONFIG.auto_followup_settings(do_funil)
    retorno['enabled'] == true && retorno['mode'] != SO_LEMBRA
  end

  # Só o funil que não é de venda manda lembrete (`Crm::ServiceRemindersJob`).
  def lembretes(do_funil)
    return [] if do_funil.counts_as_sale?

    ajustes = CONFIG.service_reminders_settings(do_funil)
    CONFIG::SERVICE_REMINDER_KINDS.select { |lembrete| ajustes[lembrete] }
  end

  # "Me chama amanhã": o retorno combinado que a própria plataforma manda.
  def combinado_fala?(do_funil)
    CONFIG.pipeline_ai_enabled?(do_funil) && CONFIG.pipeline_callback_enabled?(do_funil) &&
      FALA_NO_RETORNO.include?(CONFIG.pipeline_callback_mode(do_funil))
  end

  def avisa?(do_funil, aviso) = ligado?(mapa(do_funil.metadata.to_h[aviso])['enabled'])

  # Pelo mesmo esquema que marca o envio no corpo (`x-sem-volta`), com os passos gravados.
  def manda?(automacao)
    passos = automacao.steps.map { |passo| passo.attributes.slice('action_type', 'action_config') }
    ::Autonomia::Guide::Formatos::Conferencia.new(ETAPA, { 'steps' => passos }, conta: account).sem_volta?
  end
end
