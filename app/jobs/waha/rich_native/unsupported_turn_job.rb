# O rastro, no painel de Desempenho do agente de IA, da bolha "abra no celular" e do aviso de visualização única que a
# caixa WAHA comum recebeu com a flag `whatsapp_rich_native` (chat#1709, rodada de correção). Essas mensagens não são
# turno (Waha::RichNative::AgentListenerGuard): a IA não responde a elas. O evento `skipped_mensagem_sem_suporte` diz
# que a IA ficou CALADA, então só é gravado quando o turno inteiro em volta da mensagem é calado, pela mesma regra do
# settle (Waha::RichNative::TurnKinds.silent_reason): numa rajada [texto, bolha], a IA respondeu ao texto e não houve
# silêncio. Por isso o job espera o debounce do agente (as mensagens que chegam nele entram no mesmo turno) antes de
# conferir. #3211: a bolha não é turno, então a marca do debounce costuma ser a do turno ANTERIOR: ela só vale quando é
# desta mensagem ou de uma mais nova (`pending_message_id` >= o id da bolha), e aí a janela é a do settle gravada nela
# (Autonomia::Agents::Operate::EsperaDaFala.janela_do_settle). Senão, a espera que uma rajada teria agora
# (EsperaDaFala.da_rajada). Nos dois casos, com o teto da fila quando o agente a tem. Com as opções desligadas, o
# debounce de sempre.
# Uma vez por mensagem; conversa sem agente elegível (com pessoa responsável, agente desligado): nada.
class Waha::RichNative::UnsupportedTurnJob < ApplicationJob
  queue_as :medium
  EVENT_TYPE = :skipped_mensagem_sem_suporte
  SILENCE_TYPES = %i[skipped_mensagem_sem_suporte skipped_mensagem_apagada skipped_escolha_retirada].freeze

  def perform(conversation_id, message_id, phase = 'trigger')
    message = Message.find_by(id: message_id, conversation_id: conversation_id)
    agent = message && agent_for(message.conversation)
    return if agent.nil?
    return wait_for_the_turn(agent, message.conversation, message_id) unless phase == 'settle'

    turn = turn_of(message.conversation, message)
    record!(agent, message.conversation, message, turn) if Waha::RichNative::TurnKinds.turn_silence(turn).present?
  end

  private

  def agent_for(conversation)
    return unless ::Autonomia::Agents::Config.enabled?(conversation.account)

    ::Autonomia::Agents::Operate.eligible_agent_inbox(conversation)&.agent
  end

  def wait_for_the_turn(agent, conversation, message_id)
    self.class.set(wait: janela_do_turno(agent, conversation, message_id)).perform_later(conversation.id, message_id, 'settle')
  end

  def janela_do_turno(agent, conversation, message_id)
    espera = ::Autonomia::Agents::Operate::EsperaDaFala
    marca = conversation.additional_attributes.to_h[::Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY]
    return espera.janela_do_settle(agent: agent, marca: marca, inbox: conversation.inbox, com_a_fila: true) if marca_do_turno?(marca, message_id)

    janela = espera.da_rajada(agent: agent, conversation_id: conversation.id, inbox: conversation.inbox)
    ::Autonomia::Agents::ParidadeDaConversa.em_fila?(agent, conversation.inbox) ? janela + espera::TETO_DA_FILA : janela
  end

  def marca_do_turno?(marca, message_id)
    marca.is_a?(Hash) && marca['pending_message_id'].to_i >= message_id.to_i
  end

  # As mensagens do cliente entre a última resposta (nossa, de pessoa ou robô) antes da bolha e a primeira depois dela.
  # O silêncio é decidido pela regra do settle (Waha::RichNative::TurnKinds.turn_silence), com o mesmo filtro do voto
  # retirado ou trocado.
  def turn_of(conversation, message)
    chat = conversation.messages.sem_importadas.where(private: false).where.not(message_type: :activity).reorder(:id)
    replies = chat.where.not(message_type: :incoming)
    before = replies.where(id: ...message.id).last
    after = replies.where('id > ?', message.id).first
    turn = chat.incoming.where('id > ?', before&.id.to_i)
    turn = after ? turn.where(id: ...after.id) : turn
    turn.to_a
  end

  # Um silêncio por turno: o settle (Waha::RichNative::AgentTurnGuard) já pode ter gravado o dele para outra mensagem do
  # mesmo turno (um voto retirado junto da bolha).
  def record!(agent, conversation, message, turn)
    return if agent.events.exists?(event_type: SILENCE_TYPES, conversation_id: conversation.id, message_id: turn.map(&:id))

    ::Autonomia::Agents::Operate::EventLogger.create!(agent: agent, conversation: conversation, event_type: EVENT_TYPE,
                                                      message_id: message.id,
                                                      handoff_reason: Waha::RichNative::AgentTurnGuard::UNSUPPORTED_REASON)
  end
end
