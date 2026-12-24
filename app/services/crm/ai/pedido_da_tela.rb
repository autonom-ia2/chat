# A mensagem que a tela pode mandar outra vez (#4189). A internet cai, a tela não sabe se ela chegou, e a manda de novo
# com o id que sorteou para ela: volta a resposta que já saiu, sem gerar outra.
#
# O id da tela não é a chave do pedido: quem sorteia a dele é o servidor (`InteractiveRequest`). Aqui fica só o caminho de
# um para o outro, com a pessoa, a conversa e a operação na chave: o mesmo id, vindo de outra, é outra mensagem.
class Crm::Ai::PedidoDaTela
  PREFIXO = 'crm:ai:pedido_da_tela'.freeze

  # O bloco diz em quantos segundos a resposta já teria saído; só é chamado quando o pedido está sem resposta.
  def initialize(id, account_user:, operation:, conversation_id:, integration_token_id: nil, &tempo_maximo)
    @chave = [PREFIXO, account_user.id, integration_token_id || '-', operation, conversation_id, id].join(':')
    @tempo_maximo = tempo_maximo
  end

  # -> o id do pedido que já existe para a mensagem, ou nil quando ela precisa de outro: nunca chegou, venceu, falhou ou
  # parou no meio (o processo caiu). O que não serve mais sai do caminho.
  def atual
    pedido = Redis::Alfred.get(@chave)
    return if pedido.nil?
    return pedido if serve?(pedido)

    soltar(pedido)
    nil
  end

  # -> false quando outro envio da mesma mensagem chegou antes.
  def guardar(pedido)
    Redis::Alfred.set(@chave, pedido, nx: true, ex: Crm::Ai::InteractiveRequest::TTL.to_i)
  end

  # O pedido sai junto: o job que ainda aparecer não o encontra, e não gera uma resposta que ninguém espera.
  def soltar(pedido)
    Redis::Alfred.delete_if_equals(@chave, pedido)
    Crm::Ai::InteractiveRequest.descartar(pedido)
  end

  private

  def serve?(pedido)
    dados = Crm::Ai::InteractiveRequest.read(pedido)
    case dados && dados['status']
    when 'done' then dados.dig('result', 'available') != false
    when 'pending' then Crm::Ai::InteractiveRequest.segundos_sem_resposta(pedido) <= @tempo_maximo.call
    else false
    end
  end
end
