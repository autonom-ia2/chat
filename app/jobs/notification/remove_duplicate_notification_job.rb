class Notification::RemoveDuplicateNotificationJob < ApplicationJob
  queue_as :default

  def perform(notification)
    return unless notification.is_a?(Notification)

    user_id = notification.user_id
    primary_actor_id = notification.primary_actor_id

    # Find older notifications with the same user and primary_actor_id
    # Um pedido (#4143, `meta.pedido`) espera alguém: o aviso do dia, com o mesmo ator, não o apaga.
    # O tipo do ator entra junto: o aviso 5 do Guia (#935) não é a conversa 5.
    duplicate_notifications = Notification.where(user_id: user_id, primary_actor_type: notification.primary_actor_type,
                                                 primary_actor_id: primary_actor_id)
                                          .where("notifications.meta->>'pedido' IS NOT DISTINCT FROM ?", notification.meta.to_h['pedido'])
                                          .order(created_at: :desc)

    # Skip the first one (the latest notification) and destroy the rest
    duplicate_notifications.offset(1).each(&:destroy)
  end
end
