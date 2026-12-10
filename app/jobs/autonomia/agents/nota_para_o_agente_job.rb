# Neutraliza uma nota interna da equipe para o agente (Autonomia::Agents::NotaParaOAgente, #3606). Confere de novo se
# a nota ainda serve e se a versão neutra já está em dia: entre o enfileirar e o rodar, a nota pode ter sido editada,
# apagada ou neutralizada por outro job.
#
# Provedor fora do ar ou resposta fora do schema: no máximo 2 novas tentativas (attempts: 3 conta a primeira). Esgotado,
# registra no log e no rastreador e grava a falha na nota, que fica de fora até ser editada (o modelo não é chamado de
# novo a cada turno). Sem chave de IA na conta: só o log; a memória enfileira de novo depois da janela, sem custo.
class Autonomia::Agents::NotaParaOAgenteJob < ApplicationJob
  queue_as :low

  retry_on Crm::Ai::ResponsesClient::Error, Autonomia::Agents::NotaParaOAgente::InvalidAnswer, wait: 30.seconds, attempts: 3 do |job, erro|
    message_id, origem = job.arguments
    nota = Message.find_by(id: message_id)
    Rails.logger.error("[autonomia][nota_para_o_agente] desistiu message=#{message_id} erro=#{erro.class}")
    ChatwootExceptionTracker.new(erro, account: nota&.account).capture_exception
    Autonomia::Agents::NotaParaOAgente.new(nota).falhou!(origem) if nota && origem
  end

  discard_on Autonomia::Agents::NotaParaOAgente::Unavailable do |job, erro|
    Rails.logger.warn("[autonomia][nota_para_o_agente] sem_ia message=#{job.arguments.first} motivo=#{erro.message}")
  end

  # `origem`: o hash do conteúdo quando a nota foi enfileirada. Se a nota mudou desde então, este job não serve mais
  # (a edição enfileirou o dela).
  def perform(message_id, origem = nil)
    nota = Message.find_by(id: message_id)
    return unless Autonomia::Agents::NotaParaOAgente.serve?(nota) && !Autonomia::Agents::NotaParaOAgente.em_dia?(nota)
    return if origem && origem != Autonomia::Agents::NotaParaOAgente.origem(nota)

    Autonomia::Agents::NotaParaOAgente.new(nota).perform
  end
end
