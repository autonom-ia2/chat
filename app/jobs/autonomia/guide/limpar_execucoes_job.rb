# Apaga o que o Guia fez há mais de 5 dias (#855). Passado o prazo, não há mais
# desfazer, e o "antes" guardado — que pode incluir dado de contato — não tem
# por que continuar no banco.
#
# #936 — a tarefa longa vence junto: a amostra (antes e depois de 10 itens) e os
# itens saem com ela.
#
# #4082 — a execução com campanha que ainda pode ser cancelada fica até ela sair ou ser cancelada, sem o "antes": o cartão
# da conversa mostra como a campanha está e cancela. Quando sai, a conversa guarda como ela terminou.
class Autonomia::Guide::LimparExecucoesJob < ApplicationJob
  queue_as :scheduled_jobs

  # O que a pessoa acabou de desfazer ainda pode ter job na fila lendo o "antes" (`DevolverEtiquetaJob`).
  ACABOU_DE_DESFAZER = 1.day

  def perform
    vencidas = ::Autonomia::Guide::Execucao.where(expira_em: ..Time.current)
    a_apagar = vencidas.where(desfeita_em: nil).or(vencidas.where(desfeita_em: ..ACABOU_DE_DESFAZER.ago))
    com_campanha = a_apagar.where('passos @> ?', [{ campanha: {} }].to_json).to_a
    abertas, encerradas = com_campanha.partition { |execucao| ::Autonomia::Guide::CartaoDaCampanha::DoPasso.em_aberto?(execucao) }
    abertas.each { |execucao| execucao.mudancas.delete_all }
    encerradas.each { |execucao| guardar_na_conversa(execucao) }
    a_apagar.where.not(id: abertas).in_batches(of: 500).delete_all
    ::Autonomia::Guide::Tarefa.where(expira_em: ..Time.current).find_each(&:destroy!)
  end

  private

  def guardar_na_conversa(execucao)
    passos = I18n.with_locale(execucao.account.locale || I18n.default_locale) { execucao.resumo['passos'] }
    ::Autonomia::Guide::Turno.where(execution_id: execucao.id).update_all(passos: passos) # rubocop:disable Rails/SkipsModelValidations
  end
end
