# Quem ainda ouvia sai da lista depois que a ligação fecha (#3890; Waha::Ligacoes::Ouvintes.acabou!). Fora da transação
# de quem encerra: o fim da ligação (status, conversa, aviso aos navegadores) nunca depende do ouvinte. Se a fila rodar
# antes do commit, a trava espera o fim gravar e a leitura travada já vê a ligação encerrada.
class Waha::Ligacoes::OuvintesDoFimJob < ApplicationJob
  queue_as :low

  def perform(call_id)
    call = Call.find_by(id: call_id)
    return if call.nil?

    Waha::Ligacoes::Ouvintes.registrar!(call, [])
  rescue StandardError => e
    # A lista fica como estava: a tela de quem atende já tirou a ligação, e a linha listen_end é o que se perde.
    ChatwootExceptionTracker.new(e, account: call&.account).capture_exception
  end
end
