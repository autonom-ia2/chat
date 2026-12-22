# IA cuida dos comentários (#4010): a vez de uma pessoa na fila do limite por hora da Meta (EsperaDoLimite). Só ids nos argumentos.
# Quando acaba, chama o próximo da fila; com o limite de novo, a fila da caixa para e a varredura recomeça depois.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob < ApplicationJob
  queue_as :low

  def perform(inbox_id, comment_id)
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    lugar = espera.lugar(inbox_id, comment_id)
    resolver(espera, lugar, inbox_id, comment_id) if lugar
  rescue StandardError => e
    # Um defeito num comentário não prende os de trás: ele fica para depois, até os 7 dias.
    espera.adiar!(inbox_id, comment_id)
    ChatwootExceptionTracker.new(e, account: Account.find_by(id: lugar&.comentario&.account_id)).capture_exception
  ensure
    espera.terminou!(inbox_id, comment_id)
    espera.chamar(inbox_id)
  end

  private

  def resolver(espera, lugar, inbox_id, comment_id)
    desfecho = Crm::MetaAds::ComentariosIa::CuidarDaEspera.new(lugar).call
    return if desfecho == :limite
    return espera.adiar!(inbox_id, comment_id) if desfecho == :depois

    espera.abriu!(inbox_id) if desfecho == :mandou
    sair_da_fila(espera, lugar, inbox_id, comment_id)
  end

  def sair_da_fila(espera, lugar, inbox_id, comment_id)
    registro = Crm::MetaAds::ComentariosIa::Registro
    registro.soltar!(lugar.comentario, registro::NA_FILA)
    espera.sair!(inbox_id, comment_id)
    return unless lugar.de_novo

    registro.tentou_pelo_dono!(Crm::MetaAds::ComentariosIa::Cuidar.registrado(lugar.comentario))
    espera.pedido_andou!(lugar.care_id)
  end
end
