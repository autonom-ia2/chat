# O e-mail antigo de canal desconectado (`ChannelNotificationsMailer`), agora só para o administrador que não recebeu o do
# Guia (#4130). O aviso urgente do Guia já leva um e-mail no idioma da conta, com o nome da caixa: os dois juntos dobravam o
# mesmo problema.
#
# Sai depois de uma ESPERA, porque no WhatsApp oficial o aviso do Guia só nasce quando a checagem confirma a perda. Quem não
# recebeu o aviso, ou desligou o e-mail dele, continua com o antigo: ninguém fica sem saber de uma queda. Se a caixa voltou
# antes, nada sai.
class Inboxes::EmailDaQuedaJob < ApplicationJob
  queue_as :default

  ESPERA = 10.minutes
  # Como começa a `chave` dos avisos que falam da queda. Outro aviso urgente da mesma caixa não conta.
  DA_QUEDA = %w[canal_caiu email_parado whatsapp_oficial_sem_acesso].freeze

  def perform(canal, tipo, caiu_em)
    return unless canal.inbox.present? && canal.reauthorization_required?
    # Voltou e caiu de novo durante a espera: quem cuida é o e-mail da queda nova.
    return unless [nil, caiu_em].include?(canal.desconectado_desde)

    emails = canal.account.administrators.where.not(id: avisados(canal, caiu_em)).pluck(:email)
    return if emails.empty?

    AdministratorNotifications::ChannelNotificationsMailer.with(account: canal.account).public_send(tipo, canal.inbox, to: emails).deliver_later
  end

  private

  # Quem recebeu o aviso urgente desta queda e recebe o e-mail dele (`Notification::EmailNotificationService`). O e-mail nasce da
  # notificação: o aviso cuja entrega parou antes dela não conta.
  def avisados(canal, caiu_em)
    ids = Autonomia::Guide::Aviso.where(account: canal.account, gravidade: Autonomia::Guide::Aviso::URGENTE, created_at: Time.zone.at(caiu_em)..)
                                 .where('sinal @> ?', { inbox_id: canal.inbox.id }.to_json)
                                 .where("split_part(chave, ':', 1) IN (?)", DA_QUEDA).joins(:notifications).distinct.pluck(:user_id)
    NotificationSetting.where(account: canal.account, user_id: ids).includes(:user)
                       .select { |preferencia| preferencia.email_guide_alert? && preferencia.user.confirmed_at }.map(&:user_id)
  end
end
