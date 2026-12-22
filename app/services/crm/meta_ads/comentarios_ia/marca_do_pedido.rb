# IA cuida dos comentários (#3489, #4039): a marca de que o dono pediu o privado de um comentário e o pedido terminou (mandou, foi recusado
# ou não pôde). Uma linha por comentário (Registro::TENTOU_O_DONO); cada pedido troca a hora, que a tela lê para saber que acabou.
#
# A marca também conta, em `ai_reason`: o "Tentar de novo" para todos é uma segunda tentativa, e só uma.
# - SEM_ENVIO: a pessoa esperava a vez, do agente ou do dono, e ele desligou o privado. Nada foi mandado;
# - PRIMEIRA: o pedido que veio depois disso é o primeiro envio dela;
# - DE_NOVO: outro pedido, depois de um que já tinha terminado: o reenvio para todos para aí;
# - vazio: um pedido só. Quem pediu o material esperava por ele; dos outros, a primeira tentativa foi a do agente (Painel).
#
# O pedido que vai para a fila do limite passa aqui duas vezes, ao entrar e quando a vez acaba: só o que já estava marcado antes de ele
# entrar é outro pedido.
module Crm::MetaAds::ComentariosIa::MarcaDoPedido
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro
  DE_NOVO = 'owner_asked_again'.freeze
  SEM_ENVIO = 'owner_not_sent'.freeze
  PRIMEIRA = 'owner_first_send'.freeze

  module_function

  def terminou!(comentario)
    agora = Time.current
    entrou = na_fila_desde(comentario)
    de_antes = entrou ? marca(comentario).where(at: ...entrou) : marca(comentario)
    trocar!(de_antes.where(ai_reason: [nil, PRIMEIRA]), ai_reason: DE_NOVO)
    trocar!(de_antes.where(ai_reason: SEM_ENVIO), ai_reason: PRIMEIRA)
    return if trocar!(marca(comentario), at: agora).positive?

    REGISTRO.registrar!(comentario, REGISTRO::TENTOU_O_DONO)
  end

  # A vez na fila acabou, e o comentário ainda está nela. `do_dono`: foi ele quem pôs a pessoa na fila, não o agente.
  def saiu_da_fila!(comentario, do_dono:)
    if REGISTRO.linha(comentario, 'kept_for_owner').exists?(ai_reason: REGISTRO::DESLIGADO_NA_FILA)
      sem_envio!(comentario)
    elsif do_dono
      terminou!(comentario)
    end
  end

  # A marca feita ao entrar na fila não vale como tentativa; a de um pedido de antes, que chegou a terminar, continua valendo.
  def sem_envio!(comentario)
    desta_vez = marca(comentario).where(ai_reason: [nil, PRIMEIRA], at: na_fila_desde(comentario)..)
    trocar!(desta_vez, ai_reason: SEM_ENVIO, at: Time.current)
    REGISTRO.registrar!(comentario, REGISTRO::TENTOU_O_DONO, motivo: SEM_ENVIO) unless marca(comentario).exists?
  end

  def trocar!(linhas, **valores)
    linhas.update_all(valores.merge(updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
  end

  def marca(comentario)
    REGISTRO.linha(comentario, REGISTRO::TENTOU_O_DONO)
  end

  def na_fila_desde(comentario)
    REGISTRO.linha(comentario, REGISTRO::NA_FILA).minimum(:at)
  end
end
