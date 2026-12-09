# O e-mail do Waha::Ligacoes::AvisoDaEquipe (#3508): texto simples para a caixa de atendimento da equipe da stack. Diz
# a conta, a caixa e a saúde do motor; nunca o número de quem ligou.
class Waha::Ligacoes::AvisoDaEquipeMailer < ApplicationMailer
  SAUDE = %w[accepting usedBytes capBytes freeBytes pendingCount oldestPendingSeconds].freeze

  def problema(inbox, problema, saude)
    return unless smtp_config_set_or_development?

    chave = "waha_calls.team_alert.#{problema}"
    texto = [
      I18n.t("#{chave}.body"),
      I18n.t('waha_calls.team_alert.where', account: inbox.account_id, inbox: inbox.id, inbox_name: inbox.name),
      saude.slice(*SAUDE).map { |nome, valor| "#{nome}: #{valor}" }.join("\n")
    ].compact_blank.join("\n\n")
    mail(to: Waha::Ligacoes::AvisoDaEquipe.endereco, subject: I18n.t("#{chave}.subject")) { |format| format.text { render plain: texto } }
  end
end
