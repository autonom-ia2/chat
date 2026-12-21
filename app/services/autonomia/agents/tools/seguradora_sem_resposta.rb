# A SEGURADORA QUE NÃO RESPONDEU (#4019): a nota à equipe só quando o agente desiste.
#
# As falhas dos agentes prontos (Akad, Justos, Universal) mandam o modelo tentar mais uma vez. A nota "o sistema da seguradora
# não respondeu" saía já na primeira falha e ficava na conversa mesmo quando a nova tentativa dava certo: a equipe lia
# "assuma esta conversa" numa cotação que tinha saído. Aqui as falhas da seguradora na conversa são contadas, e a nota sai na
# segunda seguida. A conta é da conversa, não da ação: com a seguradora fora, uma falha em conferir a empresa e outra em cotar
# já são a desistência. Qualquer ferramenta do agente que volta sem recusa zera a conta (`respondeu`, chamado pelo
# `Answerer`) e tira a falha da lista da nota do encaminhamento: a seguradora voltou, e a falha de antes não explica mais
# nada. Se o agente desistir depois de uma falha só e passar a conversa, quem avisa a equipe é a nota do encaminhamento
# (`RecusasRecentes::NA_NOTA` inclui `indisponivel`).
#
# NUNCA LEVANTA: sem Redis, vale o comportamento antigo (a nota sai), porque perder o aviso é pior que repeti-lo.
module Autonomia::Agents::Tools::SeguradoraSemResposta
  CHAVE = 'autonomia:seguradora_sem_resposta:%<conversa>d'.freeze
  MOTIVO = 'indisponivel'.freeze
  # Só para a conta não ficar para sempre: quem zera é a ferramenta que volta sem recusa.
  VALIDADE = 30.minutes

  module_function

  # -> true quando esta é a segunda falha seguida da seguradora na conversa (ou quando não dá para contar).
  def desistiu?(conversa_id)
    return true if conversa_id.blank?

    chave = format(CHAVE, conversa: conversa_id)
    vezes = Redis::Alfred.incr(chave)
    Redis::Alfred.expire(chave, VALIDADE.to_i)
    vezes >= 2
  rescue Redis::BaseError => e
    Rails.logger.warn("[autonomia][seguradora_sem_resposta] contagem_falhou conversa=#{conversa_id} #{e.class}")
    true
  end

  # Uma ferramenta do agente voltou sem recusa: a conta zera, e a falha sai da lista da nota do encaminhamento.
  def respondeu(conversa_id)
    return if conversa_id.blank?

    Redis::Alfred.delete(format(CHAVE, conversa: conversa_id))
    Redis::Alfred.lrem(format(Autonomia::Agents::Tools::RecusasRecentes::CHAVE, conversa: conversa_id), MOTIVO)
    nil
  rescue Redis::BaseError => e
    Rails.logger.warn("[autonomia][seguradora_sem_resposta] zerar_falhou conversa=#{conversa_id} #{e.class}")
    nil
  end
end
