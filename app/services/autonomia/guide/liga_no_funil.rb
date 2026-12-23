# Pedidos do CRM que mandam mensagem ao cliente antes de dar tempo de desfazer (#4085): agendar um envio para agora, e
# mover vários cards de uma vez para uma etapa que manda mensagem. Mover um card só segue na hora, como arrastar no
# quadro: a automação é da conta, que a ligou. Ligar o retorno automático, os lembretes ou o aviso de venda do funil
# também: é ajuste, e o Desfazer desliga.
class Autonomia::Guide::LigaNoFunil < Autonomia::Guide::RegraDoPedido
  REGRAS = {
    'POST crm/follow_ups' => :envio_agora?,
    **ao_editar('crm/follow_ups/:id', :envio_passa_para_agora?),
    'POST crm/follow_ups/:id/reschedule' => :envio_remarcado_para_agora?,
    'POST crm/cards/bulk' => :lote_manda_mensagem?
  }.freeze
  ENVIO = ['auto_send_message', ::Crm::FollowUp.automation_modes['auto_send_message'].to_s].freeze
  ETAPA = 'PATCH crm/stage_automations/:id'.freeze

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
    destino.present? && automacoes_do_movimento(destino).any? { |automacao| manda?(automacao) }
  end

  private

  def automacoes_do_movimento(destino)
    saindo = account.crm_cards.where(id: Array(valores['ids'])).where.not(stage_id: destino).distinct.pluck(:stage_id)
    ligadas = account.crm_stage_automations.enabled.includes(:steps)
    ligadas.on_enter.where(stage_id: destino).or(ligadas.on_exit.where(stage_id: saindo))
  end

  def follow_up = account.crm_follow_ups.find_by(id: caminho[:id])
  def agora?(modo, quando) = ENVIO.include?(modo.to_s) && em_breve?(quando)

  # Pelo mesmo esquema que marca o envio no corpo (`x-sem-volta`), com os passos gravados.
  def manda?(automacao)
    passos = automacao.steps.map { |passo| passo.attributes.slice('action_type', 'action_config') }
    ::Autonomia::Guide::Formatos::Conferencia.new(ETAPA, { 'steps' => passos }, conta: account).sem_volta?
  end
end
