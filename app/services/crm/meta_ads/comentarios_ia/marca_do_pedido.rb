# IA cuida dos comentários (#3489, #4039): a marca de que o dono pediu o privado de um comentário e o pedido terminou (mandou, foi recusado
# ou não pôde). Uma linha por comentário (Registro::TENTOU_O_DONO); cada pedido troca a hora, que a tela lê para saber que acabou.
#
# A marca também conta: com o segundo pedido (`ai_reason` DE_NOVO), o "Tentar de novo" para todos para aí. O pedido que vai para a fila do
# limite passa aqui duas vezes, ao entrar e quando a vez acaba: só o que já estava marcado antes de ele entrar é outro pedido.
module Crm::MetaAds::ComentariosIa::MarcaDoPedido
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro
  DE_NOVO = 'owner_asked_again'.freeze

  module_function

  def terminou!(comentario)
    agora = Time.current
    entrou = na_fila_desde(comentario)
    de_antes = entrou ? marca(comentario).where(at: ...entrou) : marca(comentario)
    de_antes.update_all(ai_reason: DE_NOVO) # rubocop:disable Rails/SkipsModelValidations
    return if marca(comentario).update_all(at: agora, updated_at: agora).positive? # rubocop:disable Rails/SkipsModelValidations

    REGISTRO.registrar!(comentario, REGISTRO::TENTOU_O_DONO)
  end

  # A vez na fila acabou, e o comentário ainda está nela. Se a pessoa saiu porque o dono desligou o privado, nada foi mandado: o pedido não
  # gasta a tentativa dela, e a marca feita ao entrar sai.
  def saiu_da_fila!(comentario)
    return terminou!(comentario) unless REGISTRO.linha(comentario, 'kept_for_owner').exists?(ai_reason: REGISTRO::DESLIGADO_NA_FILA)

    marca(comentario).where(ai_reason: nil, at: na_fila_desde(comentario)..).delete_all
  end

  def marca(comentario)
    REGISTRO.linha(comentario, REGISTRO::TENTOU_O_DONO)
  end

  def na_fila_desde(comentario)
    REGISTRO.linha(comentario, REGISTRO::NA_FILA).minimum(:at)
  end
end
