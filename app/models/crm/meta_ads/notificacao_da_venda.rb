# Os dois avisos da venda na conversa (#4010) dentro do model de notificação do Chatwoot, no molde do Widget::NotificacaoDoSiteNoAr.
#
# - `venda_no_direct`: "Mari quer comprar" ou "Mari perguntou um preço" (o caso vem em `meta`). O ator é a conversa, e o segundo ator, a
#   mensagem dela. O número que ela deixou nunca vai no título.
# - `direct_parado`: a caixa que vende ficou sem ninguém respondendo. O ator é o canal do Instagram.
#
# Quem recebe e quem manda para o aparelho é a Venda::Avisar: aqui a criação só limpa o aviso repetido, sem e-mail.
module Crm::MetaAds::NotificacaoDaVenda
  # Os números do banco (Notification::NOTIFICATION_TYPES).
  TIPOS = { venda_no_direct: 21, direct_parado: 22 }.freeze
  TEXTOS = 'notifications.venda_no_direct'.freeze

  def da_venda? = TIPOS.key?(notification_type.to_s.to_sym)

  def push_message_title
    return super unless da_venda?
    return I18n.t('notifications.notification_title.direct_parado') if direct_parado?

    caso = meta.to_h['caso'] == 'price' ? 'price' : 'wants'
    I18n.t("notifications.notification_title.venda_no_direct_#{caso}", nome: conversation.contact.name.presence || I18n.t("#{TEXTOS}.alguem"))
  end

  # O cartão do sino mostra só este texto, e põe em negrito o que vem antes do primeiro ":": o título vai junto.
  def push_message_body
    da_venda? ? "#{push_message_title.tr(':', ' ')}: #{corpo_no_aparelho}" : super
  end

  # No aparelho, o título já aparece em cima.
  def corpo_no_aparelho
    return unless da_venda?

    direct_parado? ? I18n.t('notifications.direct_parado.corpo') : message_content(secondary_actor)
  end

  private

  def process_notification_delivery
    return super unless da_venda?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end
end
