# A SEGURADORA QUE NÃO RESPONDEU (#4019): a nota à equipe só quando o agente desiste.
#
# As falhas dos agentes prontos (Akad, Justos, Universal) mandam o modelo tentar a mesma ação mais uma vez. A nota "o sistema
# da seguradora não respondeu" saía já na primeira falha e ficava na conversa mesmo quando a nova tentativa dava certo: a
# equipe lia "assuma esta conversa" numa cotação que tinha saído. Aqui cada falha da mesma ação, na mesma conversa, é contada
# por alguns minutos, e a nota sai na segunda seguida. Se o agente desistir depois de uma só e passar a conversa, quem avisa a
# equipe é a nota do encaminhamento (`RecusasRecentes::NA_NOTA` inclui `indisponivel`).
#
# NUNCA LEVANTA: sem Redis, vale o comportamento antigo (a nota sai), porque perder o aviso é pior que repeti-lo.
module Autonomia::Agents::Tools::SeguradoraSemResposta
  CHAVE = 'autonomia:seguradora_sem_resposta:%<seguradora>s:%<acao>s:%<conversa>d'.freeze
  # A nova tentativa vem no mesmo turno ou no seguinte, em segundos. Passado isso, uma falha nova conta de novo como a primeira.
  JANELA = 10.minutes

  module_function

  # -> true quando esta é a segunda falha seguida da ação na conversa (ou quando não dá para contar).
  def desistiu?(seguradora:, acao:, conversa_id:)
    return true if conversa_id.blank?

    chave = format(CHAVE, seguradora: seguradora, acao: acao, conversa: conversa_id)
    vezes = Redis::Alfred.incr(chave)
    Redis::Alfred.expire(chave, JANELA.to_i) if vezes == 1
    vezes >= 2
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguradora_sem_resposta] contagem_falhou conversa=#{conversa_id} #{e.class}")
    true
  end
end
