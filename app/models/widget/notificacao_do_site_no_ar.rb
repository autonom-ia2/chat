# O aviso "o chat está no ar" (#3931) dentro do model de notificação do Chatwoot, no molde do Waha::NotificacaoDaConexao: o
# título, o texto e a entrega só no painel. O ator é o canal (`Channel::WebWidget`), e o site onde o chat apareceu vem em
# `meta` (`Widget::AvisoDeChatNoAr`).
module Widget::NotificacaoDoSiteNoAr
  def push_message_title
    return super unless site_no_ar?

    I18n.t('notifications.notification_title.site_no_ar', site: meta.to_h['site'])
  end

  # O cartão do sino mostra só este texto, e põe em negrito o que vem antes do primeiro ":": o título vai junto.
  def push_message_body
    return super unless site_no_ar?

    I18n.t('notifications.site_no_ar.corpo', titulo: push_message_title)
  end

  private

  def process_notification_delivery
    return super unless site_no_ar?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end
end
