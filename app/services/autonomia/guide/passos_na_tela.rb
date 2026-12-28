# O que o cartão "O que eu fiz" sabe de cada passo além do que ficou anotado nele (#4082): se a falha foi refeita com sucesso
# e o texto da mensagem que saiu.
class Autonomia::Guide::PassosNaTela
  ENVIAR_MENSAGEM = 'POST conversations/:conversation_id/messages'.freeze
  MESMOS_DADOS = %w[acao marca].freeze
  MESMO_REGISTRO = %w[acao caminho frase].freeze

  def initialize(execucao)
    @execucao = execucao
    @passos = execucao.passos
  end

  # A tentativa que falhou e que o Guia refez com sucesso no mesmo pedido: não é falha para a pessoa. É a mesma com os
  # mesmos dados, ou com a mesma frase no mesmo registro. Só a frase não basta: a falha em outro registro sumiria. E o que
  # não tem volta (duas mensagens ao mesmo cliente) só casa pelos dados.
  def refeito?(indice)
    passo = @passos[indice]
    return false if passo['ok']

    @passos.drop(indice + 1).any? { |outro| outro['ok'] && mesma?(passo, outro) }
  end

  # -> { 'texto' => o que saiu para o cliente }, ou vazio. Lido da conversa, e não copiado no passo: a mensagem que foi
  # apagada, ou a conversa que a pessoa deixou de ver, não aparece aqui.
  def texto(indice)
    passo = @passos[indice]
    return {} unless enviou?(passo)

    { 'texto' => mensagens[passo['registro']]&.content }.compact_blank
  end

  private

  def mesma?(passo, outro)
    return true if iguais?(MESMOS_DADOS, passo, outro)

    !passo['sem_volta'] && iguais?(MESMO_REGISTRO, passo, outro)
  end

  def iguais?(chaves, passo, outro) = chaves.all? { |chave| passo[chave].present? && passo[chave] == outro[chave] }

  def enviou?(passo) = passo['ok'] && passo['acao'] == ENVIAR_MENSAGEM

  def mensagens
    @mensagens ||= @execucao.account.messages
                            .where(id: @passos.select { |passo| enviou?(passo) }.pluck('registro'), conversation_id: legiveis)
                            .reject(&:deleted).index_by(&:id)
  end

  def legiveis
    conta = @execucao.account
    ::Conversations::PermissionFilterService.new(conta.conversations, @execucao.user, conta, for_reading: true).perform.reorder(nil).select(:id)
  end
end
