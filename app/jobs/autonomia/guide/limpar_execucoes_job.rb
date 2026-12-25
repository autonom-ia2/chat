# Apaga o que o Guia fez há mais de 5 dias (#855). Passado o prazo, não há mais
# desfazer, e o "antes" guardado — que pode incluir dado de contato — não tem
# por que continuar no banco.
#
# #936 — a tarefa longa vence junto: a amostra (antes e depois de 10 itens) e os
# itens saem com ela.
class Autonomia::Guide::LimparExecucoesJob < ApplicationJob
  queue_as :scheduled_jobs

  # O que a pessoa acabou de desfazer ainda pode ter job na fila lendo o "antes" (`DevolverEtiquetaJob`).
  ACABOU_DE_DESFAZER = 1.day

  def perform
    vencidas = ::Autonomia::Guide::Execucao.where(expira_em: ..Time.current)
    vencidas.where(desfeita_em: nil).or(vencidas.where(desfeita_em: ..ACABOU_DE_DESFAZER.ago)).in_batches(of: 500).delete_all
    ::Autonomia::Guide::Tarefa.where(expira_em: ..Time.current).find_each(&:destroy!)
  end
end
