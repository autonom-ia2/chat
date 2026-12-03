# Lembrete de Atender em conversa de grupo do WhatsApp (#3337): a IA não escreve para o grupo. O que já estava agendado é
# cancelado aqui, uma vez, com o motivo na linha do tempo do card, para a equipe saber por que a mensagem não saiu. Quem
# chama já travou o lembrete (DueProcessor, no horário; ServiceReminderScheduler, na rodada de 15 minutos).
class Crm::FollowUps::LembreteEmGrupo
  MOTIVO = Crm::FollowUps::MessageSender::GROUP_REASON

  def self.cancelar(follow_up, now:)
    follow_up.update!(status: :canceled, canceled_at: now, metadata: follow_up.metadata.merge('canceled_reason' => MOTIVO))
    Crm::FollowUps::CardNextDueUpdater.update(follow_up.card, validar: false)
    # Depois de soltar o card: a atividade aponta para a conversa, e a sincronização trava a conversa antes do card.
    ActiveRecord.after_all_transactions_commit { registrar(follow_up) }
  end

  def self.registrar(follow_up)
    Crm::ActivityLogger.new(
      card: follow_up.card, actor: nil, event_type: 'follow_up_canceled', conversation: follow_up.conversation,
      payload: { follow_up_id: follow_up.id, title: follow_up.title, reason: MOTIVO, due_at: follow_up.due_at&.iso8601 }
    ).perform
  end
  private_class_method :registrar
end
