# IA cuida dos comentários (#4010): resolve a vez de uma pessoa na fila do limite por hora da Meta (EsperaDoLimite) e a põe onde ela
# passa a estar: fora da fila, de volta ao lugar ou para depois. Não chama ninguém: isso é do EsperaDoLimiteJob e da varredura.
class Crm::MetaAds::ComentariosIa::VezNaFila
  ESPERA = Crm::MetaAds::ComentariosIa::EsperaDoLimite
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro
  MARCA = Crm::MetaAds::ComentariosIa::MarcaDoPedido

  def initialize(inbox_id, comment_id)
    @inbox_id = inbox_id
    @comment_id = comment_id
  end

  # A linha de espera no banco é que diz se a pessoa ainda espera.
  def call
    lugar = ESPERA.lugar(@inbox_id, @comment_id)
    return ESPERA.sair!(@inbox_id, @comment_id) unless lugar && REGISTRO.esperando?(lugar.comentario)

    resolver(lugar)
  rescue StandardError => e
    # Um defeito num comentário não prende os de trás: ele fica para depois, até os 7 dias.
    ESPERA.adiar!(@inbox_id, @comment_id)
    ChatwootExceptionTracker.new(e, account: Account.find_by(id: lugar&.comentario&.account_id)).capture_exception
  end

  private

  def resolver(lugar)
    vez = Crm::MetaAds::ComentariosIa::CuidarDaEspera.new(lugar)
    desfecho = vez.call
    case desfecho
    when :limite, :parado then ESPERA.devolver!(lugar)
    when :depois then ESPERA.adiar!(@inbox_id, @comment_id)
    else
      ESPERA.abriu!(@inbox_id) if desfecho == :mandou
      sair_da_fila(lugar, vez)
    end
  end

  def sair_da_fila(lugar, vez)
    # O motivo de antes, a marca do pedido e o fim da espera juntos: se o processo morrer aqui, a vez volta e conta os mesmos envios. Sem a
    # marca, o botão voltaria para quem já ganhou a segunda tentativa.
    Crm::MetaAdsCommentAction.transaction do
      ja_enviou = MARCA.recusado_antes_da_fila?(lugar.comentario)
      vez.soltar_o_motivo_de_antes!
      MARCA.saiu_da_fila!(Crm::MetaAds::ComentariosIa::Cuidar.registrado(lugar.comentario), do_dono: lugar.de_novo, ja_enviou: ja_enviou)
      REGISTRO.soltar!(lugar.comentario, REGISTRO::NA_FILA)
    end
    ESPERA.sair!(@inbox_id, @comment_id)
    ESPERA.pedido_andou!(lugar.care_id) if lugar.de_novo
  end
end
