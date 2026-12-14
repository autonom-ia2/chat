# O aviso do Agente de Cotação no sino (#3719 PR 4) dentro do model de notificação do Chatwoot, no molde do
# Carteira::NotificacaoDaRenovacao: o título, o texto e a entrega só no painel. O ator é o plano
# (`Autonomia::PlanoDeAgente`), e a situação vem em `meta` (`Autonomia::Insurance::AvisoDoPlano`).
module Autonomia::NotificacaoDoPlano
  def push_message_title
    return super unless cotacao_plano?

    I18n.t('notifications.notification_title.cotacao_plano')
  end

  def push_message_body
    return super unless cotacao_plano?

    agente = meta.to_h['agente'].presence || I18n.t('notifications.cotacao_plano.sem_nome')
    chave = meta.to_h['situacao'] == 'pausa' ? 'pausa' : 'ultimo_dia'
    I18n.t("notifications.cotacao_plano.#{chave}", agente: agente).upcase_first
  end

  private

  def process_notification_delivery
    return super unless cotacao_plano?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end
end
