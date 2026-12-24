# O pedido de link novo de "Meus seguros" (#4145). Roda no SyncDispatcher, antes dos outros motores: a marca que ele deixa na
# mensagem diz ao agente e ao robô da caixa que ela já tem resposta. Um erro aqui não derruba a mensagem recebida: ela
# segue o atendimento normal.
class Carteira::LinkDosSegurosListener < BaseListener
  def message_created(event)
    mensagem = event.data[:message]
    Carteira::MeusSeguros::LinkNovo.receber!(mensagem) if mensagem.incoming? && !mensagem.private?
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: event.data[:message]&.account).capture_exception
  end
end
