# Os cartões que o Guia pôs na conversa neste turno, para a tela mostrar de novo ao reabrir.
module Autonomia::Guide::CartoesDoTurno
  # #3158 — os gráficos do turno, para o painel redesenhar ao reabrir a conversa. -> Array ou nil.
  def graficos
    diagnostico.is_a?(Hash) ? diagnostico['graficos'].presence : nil
  end

  # #936 — a tarefa longa planejada neste turno: o cartão volta ao reabrir a conversa e busca o
  # andamento em `GET tarefas/:id`.
  def tarefa_para_tela
    tarefa = ::Autonomia::Guide::Tarefa.where(turno_id: id).order(:id).last
    tarefa && { 'id' => tarefa.id, 'status' => tarefa.status }
  end

  # #3158 (B8b) — a revisão de conversas começada neste turno: o cartão volta ao reabrir a conversa e acompanha
  # em `GET guide/revisoes/:id`.
  def revisao_para_tela
    revisao = ::Autonomia::Guide::Revisao.where(turno_id: id).order(:id).last
    revisao && { 'id' => revisao.id, 'status' => revisao.status }
  end

  # #4253 — o ponto em que a mão da pessoa é necessária: volta ao reabrir a conversa, com a permissão de agora.
  def na_conversa_para_tela = ::Autonomia::Guide::NaConversa.para_tela(diagnostico, conversa)
end
