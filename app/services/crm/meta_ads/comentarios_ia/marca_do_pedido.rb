# IA cuida dos comentários (#3489, #4039): a marca de que o dono pediu o privado de um comentário e o pedido terminou (mandou, foi recusado
# ou não pôde). Uma linha por comentário (Registro::TENTOU_O_DONO); cada pedido troca a hora, que a tela lê para saber que acabou.
#
# A marca também conta os envios, em `ai_reason`: o "Tentar de novo" para todos é uma segunda tentativa, e só uma. Só conta o que chegou à
# Meta: entrar na fila do limite, sair dela porque o privado foi desligado ou não conseguir ler o comentário não gastam a vez de ninguém.
# - SEM_ENVIO: nada chegou à Meta ainda;
# - PRIMEIRA: um envio só, do agente ou do dono, e pelo menos um pedido que parou antes da Meta. O reenvio para todos ainda vale;
# - DE_NOVO: mais de um envio, e o reenvio para todos para aí;
# - vazio: um envio só, o do dono, e o agente não tinha mandado nada. O reenvio para todos ainda vale para quem pediu o material
#   (Painel#pode_tentar_de_novo?).
module Crm::MetaAds::ComentariosIa::MarcaDoPedido
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro
  RECUSADO = 'private_reply_failed'.freeze
  DE_NOVO = 'owner_asked_again'.freeze
  SEM_ENVIO = 'owner_not_sent'.freeze
  PRIMEIRA = 'owner_first_send'.freeze

  module_function

  # `enviou`: a Meta foi chamada neste pedido. `ja_enviou`: já tinha sido antes, e recusou. Quem enviou agora diz os dois: a recusa gravada já
  # pode ser a deste pedido.
  def acabou!(comentario, enviou:, ja_enviou: recusado?(comentario))
    contar_o_envio!(comentario) if enviou
    return if trocar!(marca(comentario), at: Time.current).positive?

    REGISTRO.registrar!(comentario, REGISTRO::TENTOU_O_DONO, motivo: primeiro_motivo(enviou, ja_enviou))
  end

  def primeiro_motivo(enviou, ja_enviou)
    return (DE_NOVO if ja_enviou) if enviou

    ja_enviou ? PRIMEIRA : SEM_ENVIO
  end

  # A vez na fila acabou. O motivo de antes já saiu (VezNaFila): a recusa que está gravada é a desta vez, e a de antes vem em `ja_enviou`,
  # vista por quem chama. `do_dono`: foi ele quem pôs a pessoa na fila; quem o agente pôs só ganha a marca se o privado foi desligado antes de
  # ele mandar.
  def saiu_da_fila!(comentario, do_dono:, ja_enviou: false)
    return acabou!(comentario, enviou: recusado?(comentario), ja_enviou: ja_enviou) if do_dono

    acabou!(comentario, enviou: false) if REGISTRO.linha(comentario, 'kept_for_owner').exists?(ai_reason: REGISTRO::DESLIGADO_NA_FILA)
  end

  def contar_o_envio!(comentario)
    trocar!(marca(comentario).where(ai_reason: [nil, PRIMEIRA]), ai_reason: DE_NOVO)
    trocar!(marca(comentario).where(ai_reason: SEM_ENVIO), ai_reason: PRIMEIRA)
  end

  def recusado?(comentario)
    REGISTRO.linha(comentario, RECUSADO).exists?
  end

  # A recusa de antes de o comentário entrar na fila. A da própria vez, se o processo morreu antes de ele sair dela, não é outro envio.
  def recusado_antes_da_fila?(comentario)
    REGISTRO.linha(comentario, RECUSADO).exists?(id: ...REGISTRO.linha(comentario, REGISTRO::NA_FILA).minimum(:id))
  end

  def marca(comentario)
    REGISTRO.linha(comentario, REGISTRO::TENTOU_O_DONO)
  end

  def trocar!(linhas, **valores)
    linhas.update_all(valores.merge(updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
  end
end
