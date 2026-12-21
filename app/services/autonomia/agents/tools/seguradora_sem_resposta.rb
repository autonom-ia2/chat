# A SEGURADORA QUE NÃO RESPONDEU (#4019): a nota à equipe só quando o agente desiste.
#
# As falhas dos agentes prontos (Akad, Justos, Universal) mandam o modelo tentar mais uma vez. A nota "o sistema da seguradora
# não respondeu" saía já na primeira falha e ficava na conversa mesmo quando a nova tentativa dava certo: a equipe lia
# "assuma esta conversa" numa cotação que tinha saído. Aqui as falhas da seguradora na conversa são contadas por uma janela
# curta, aberta na primeira, e a nota sai na segunda. A conta é da conversa, não da ação: com a seguradora fora, uma falha em
# conferir a empresa e outra em cotar já são a desistência. Se o agente desistir depois de uma falha só e passar a conversa,
# quem avisa a equipe é a nota do encaminhamento (`RecusasRecentes::NA_NOTA` inclui `indisponivel`).
#
# O que fica de fora, de propósito: a conta não zera quando a seguradora responde no meio (falha, sucesso, falha dentro da
# janela ainda avisa). Zerar pediria saber, dentro do cliente de cada seguradora, de qual conversa é a chamada; a revisão
# mostrou que zerar por "a ferramenta não recusou" apaga o aviso de uma pane de verdade.
#
# NUNCA LEVANTA: sem Redis, vale o comportamento antigo (a nota sai), porque perder o aviso é pior que repeti-lo.
module Autonomia::Agents::Tools::SeguradoraSemResposta
  CHAVE = 'autonomia:seguradora_sem_resposta:%<conversa>d'.freeze
  # A nova tentativa vem no mesmo turno ou no seguinte, em segundos. Passado isso, uma falha nova conta de novo como a primeira.
  JANELA = 10.minutes
  # O pool do Redis também falha por espera (`ConnectionPool::TimeoutError`) e pelo cliente novo (`RedisClient::Error`).
  ERROS_DO_REDIS = [Redis::BaseError, RedisClient::Error, ConnectionPool::TimeoutError].freeze

  module_function

  # -> true quando esta é a segunda falha da seguradora na conversa dentro da janela (ou quando não dá para contar).
  def desistiu?(conversa_id)
    return true if conversa_id.blank?

    chave = format(CHAVE, conversa: conversa_id)
    vezes = Redis::Alfred.incr(chave)
    Redis::Alfred.expire(chave, JANELA.to_i) if vezes == 1
    vezes >= 2
  rescue *ERROS_DO_REDIS => e
    Rails.logger.warn("[autonomia][seguradora_sem_resposta] contagem_falhou conversa=#{conversa_id} #{e.class}")
    true
  end
end
