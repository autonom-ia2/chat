# O que a IA lê para escrever ao cliente (Crm::Ai::ContextBuilder), nos dois runners: a retomada e o retorno combinado. Guarda até onde ela
# leu: se a ficha mudar de número enquanto a IA escreve (#4161), o texto não sai e a mensagem é composta de novo.
# Quem inclui tem @card e @follow_up.
module Crm::FollowUps::ContextoDoCliente
  private

  # para: a conversa que recebe; nil quando quem lê é a equipe.
  def contexto(para: @follow_up.conversation)
    return @context if @context

    @corte_lido = corte_de_agora
    @context = Crm::Ai::ContextBuilder.new(card: @card, para: para).perform
  end

  def mudou_de_numero_no_meio? = @context.present? && corte_de_agora != @corte_lido

  # A conversa é relida: na junção de fichas, ela passa para a ficha que ficou. O lembrete para a equipe pode não ter conversa.
  def corte_de_agora = Conversation.find_by(id: @follow_up.conversation_id)&.then { |conversa| Carteira::CorteDoHistorico.ultimo(conversa) }
end
