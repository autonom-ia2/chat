# O aviso do plano no sino (#3719 PR 4) dentro do model de notificação do Chatwoot, no molde do
# Carteira::NotificacaoDaRenovacao: o título, o texto e a entrega só no painel. O ator é o plano
# (`Autonomia::PlanoDeAgente`), e a situação vem em `meta` (`Autonomia::Insurance::AvisoDoPlano`). Vale para o Agente de
# Cotação (`cotacao_plano`) e para a Prospecção (`prospeccao_plano`, #3912 PR 4), cada um com os textos dele.
module Autonomia::NotificacaoDoPlano
  TIPOS_DO_PLANO = %w[cotacao_plano prospeccao_plano].freeze

  # Tira do sino de todos os avisos do plano (o OK foi dado: `AceiteDeAgente`, #3912 PR 4).
  def self.apagar_do_plano!(plano)
    return if plano.nil?

    Notification.where(primary_actor: plano, notification_type: TIPOS_DO_PLANO).destroy_all
  end

  def push_message_title
    return super unless aviso_do_plano?

    I18n.t("notifications.notification_title.#{notification_type}")
  end

  def push_message_body
    return super unless aviso_do_plano?

    agente = meta.to_h['agente'].presence || I18n.t("notifications.#{notification_type}.sem_nome")
    chave = meta.to_h['situacao'] == 'pausa' ? 'pausa' : 'ultimo_dia'
    I18n.t("notifications.#{notification_type}.#{chave}", agente: agente).upcase_first
  end

  private

  def aviso_do_plano?
    TIPOS_DO_PLANO.include?(notification_type)
  end

  def process_notification_delivery
    return super unless aviso_do_plano?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end
end
