# IA cuida dos comentários (#4010): a vez de uma pessoa na fila do limite por hora da Meta (EsperaDoLimite). Só ids nos argumentos.
# Quando acaba, chama o próximo da fila; com o limite de novo, a fila da caixa para e a varredura recomeça depois.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob < ApplicationJob
  queue_as :low

  def perform(inbox_id, comment_id)
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    # Outro job já está com este comentário: é ele que chama o próximo.
    return unless espera.comecar!(inbox_id, comment_id)

    # Sem `ensure`: se o Redis falhou e o comentário não achou o lugar novo dele, ele continua em SAINDO, e volta para a fila quando o
    # prazo passar.
    Crm::MetaAds::ComentariosIa::VezNaFila.new(inbox_id, comment_id).call
    espera.terminou!(inbox_id, comment_id)
    espera.chamar(inbox_id)
  end
end
