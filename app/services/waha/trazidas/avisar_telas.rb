# No fim da importação (#3326), um aviso só às telas abertas de quem vê a caixa: a lista, os contadores e a conversa aberta se
# releem. Nada por mensagem, porque seriam milhares. Vai só o número da caixa: cada tela busca o que a pessoa pode ver.
class Waha::Trazidas::AvisarTelas
  include Events::Types

  def initialize(trazida)
    @trazida = trazida
  end

  def perform
    return if @trazida.trazidas.zero?

    pessoas = @trazida.inbox.members.pluck(:pubsub_token) + @trazida.account.administrators.pluck(:pubsub_token)
    tokens = pessoas.compact.uniq
    return if tokens.empty?

    ActionCableBroadcastJob.perform_later(tokens, WAHA_TRAZIDA_TERMINOU, @trazida.push_event_data.merge(account_id: @trazida.account_id))
  end
end
