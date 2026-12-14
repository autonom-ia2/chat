module Enterprise::Notification
  def fcm_push_data
    data = super
    data[:call] = missed_call_push_data if voice_call_missed?
    data
  end

  def push_message_title
    return titulo_da_ia_da_conta if ia_da_conta?
    return super unless voice_call_missed?

    I18n.t('notifications.notification_title.voice_call_missed', inbox_name: primary_actor.inbox.name)
  end

  def push_message_body
    return corpo_da_ia_da_conta if ia_da_conta?
    return super unless voice_call_missed?

    missed_call_body
  end

  private

  # #3530: o aviso que veio da ligação que a agente de IA não atendeu diz quem parou e por quê.
  def da_ligacao?
    meta.to_h['origem'] == Waha::Ligacoes::AvisoAoAdmin::ORIGEM
  end

  def titulo_da_ia_da_conta
    return I18n.t('notifications.notification_title.ia_da_conta') unless da_ligacao?

    I18n.t('notifications.notification_title.ia_da_conta_ligacao', agente: meta['agente'])
  end

  def corpo_da_ia_da_conta
    chave = da_ligacao? ? 'ia_da_conta.ligacao' : 'ia_da_conta'
    I18n.t("notifications.#{chave}.#{meta.to_h['estado']}", agente: meta.to_h['agente'], default: '')
  end

  # #3508: the account's AI key notice is in-app only (push and e-mail are made for conversations).
  def process_notification_delivery
    return super unless ia_da_conta?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end

  def missed_call_body
    contact = conversation.contact
    [contact&.name, contact&.phone_number].compact_blank.join(' · ')
  end

  def missed_call_push_data
    call = secondary_actor.try(:call)
    return if call.blank?

    call.push_event_data.slice(:id, :provider_call_id, :provider, :status, :from_number)
  end
end
