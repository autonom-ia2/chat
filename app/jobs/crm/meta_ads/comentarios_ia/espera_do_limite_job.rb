# IA cuida dos comentários (#4010): a vez de uma pessoa na fila do limite por hora da Meta (EsperaDoLimite). Só ids nos argumentos.
# Quando acaba, chama o próximo da fila; com o limite de novo, a fila da caixa para e a varredura recomeça depois.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob < ApplicationJob
  queue_as :low

  def perform(inbox_id, comment_id)
    @espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    @inbox_id = inbox_id
    @comment_id = comment_id
    # Outro job já está com este comentário: é ele que chama o próximo.
    return unless @espera.comecar!(inbox_id, comment_id)

    # Sem `ensure`: se o Redis falhou e o comentário não achou o lugar novo dele, ele continua em SAINDO, e volta para a fila quando o
    # prazo passar.
    na_vez
    @espera.terminou!(inbox_id, comment_id)
    @espera.chamar(inbox_id)
  end

  private

  # A linha de espera no banco é que diz se a pessoa ainda espera.
  def na_vez
    lugar = @espera.lugar(@inbox_id, @comment_id)
    return @espera.sair!(@inbox_id, @comment_id) unless lugar && Crm::MetaAds::ComentariosIa::Registro.esperando?(lugar.comentario)

    resolver(lugar)
  rescue StandardError => e
    # Um defeito num comentário não prende os de trás: ele fica para depois, até os 7 dias.
    @espera.adiar!(@inbox_id, @comment_id)
    ChatwootExceptionTracker.new(e, account: Account.find_by(id: lugar&.comentario&.account_id)).capture_exception
  end

  def resolver(lugar)
    desfecho = Crm::MetaAds::ComentariosIa::CuidarDaEspera.new(lugar).call
    case desfecho
    when :limite then @espera.devolver!(lugar)
    when :depois then @espera.adiar!(@inbox_id, @comment_id)
    when :parado then @espera.parar!(lugar)
    else
      @espera.abriu!(@inbox_id) if desfecho == :mandou
      sair_da_fila(lugar)
    end
  end

  def sair_da_fila(lugar)
    registro = Crm::MetaAds::ComentariosIa::Registro
    # A marca do pedido e o fim da espera juntos: sem a marca, o botão voltaria para quem já ganhou a segunda tentativa.
    Crm::MetaAdsCommentAction.transaction do
      registro.tentou_pelo_dono!(Crm::MetaAds::ComentariosIa::Cuidar.registrado(lugar.comentario)) if lugar.de_novo
      registro.soltar!(lugar.comentario, registro::NA_FILA)
    end
    @espera.sair!(@inbox_id, @comment_id)
    @espera.pedido_andou!(lugar.care_id) if lugar.de_novo
  end
end
