# A ligação perdida e o resumo pronto reavaliam o card da conversa (#3637, item 2). Antes, a ligação nunca disparava a
# avaliação: a linha dela na conversa é `activity`, e o CRM descarta atividade (ConversationObserverListener).
#
# O mesmo agendador da mensagem nova (Crm::Ai::Observer#schedule_evaluation, com o debounce de sempre): a ligação que
# chega no meio de uma rajada de mensagens não paga outra avaliação. Só o card aberto em foco na conversa
# (Crm::Assunto.funil_atual), na caixa com o CRM ligado; a ligação não cria card nem conta como atividade dele (o
# StaleCardsJob não volta a avaliá-lo por causa dela). A ligação recebida não reavalia: no toque ainda não há o que ler.
class Crm::ReavaliarPelaLigacaoJob < ApplicationJob
  queue_as :low

  def perform(conversation_id)
    return unless Crm::Config.enabled? && Crm::Ai::Config.enabled?

    conversation = Conversation.find_by(id: conversation_id)
    return if conversation.nil? || Waha::IntegracaoDoConector.da_integracao?(conversation) || crm_desligado_na_caixa?(conversation)

    card = Crm::Assunto.funil_atual(conversation)
    Crm::Ai::Observer.new(card: card).schedule_evaluation if card
  end

  private

  # O mesmo critério do CardSyncer: caixa sem configuração do CRM conta como ligada.
  def crm_desligado_na_caixa?(conversation)
    setting = conversation.account.crm_inbox_settings.find_by(inbox_id: conversation.inbox_id)
    setting.present? && !setting.crm_enabled?
  end
end
