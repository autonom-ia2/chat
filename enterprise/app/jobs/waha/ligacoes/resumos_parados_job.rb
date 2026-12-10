# Refaz o resumo das ligações gravadas dos últimos 7 dias que ainda não têm (#3508): roda quando a conta cola, troca ou
# religa a chave da OpenAI. As ligações seguintes ganham o resumo sozinhas, ao chegar a gravação (a da agente de IA, ao
# terminar, pelas falas: #3606).
class Waha::Ligacoes::ResumosParadosJob < ApplicationJob
  queue_as :low

  JANELA = 7.days

  def perform(account_id)
    Call.waha.where(account_id: account_id, created_at: JANELA.ago..).find_each do |call|
      next unless Waha::Ligacoes::Gravacao::GUARDADAS.include?(Waha::Ligacoes::Gravacao.estado(call)) || falas_da_agente?(call)
      next if Waha::Ligacoes::Resumo.feito_ou_fazendo?(call)

      Waha::Ligacoes::ResumoJob.perform_later(call.id)
    end
  end

  private

  # #3606 (P6): a ligação da agente de IA se resume pelas falas dela, sem gravação. Só a que já terminou: a que ainda
  # está em curso ganharia um resumo do começo, e o fim (Fim.pedir_o_resumo_das_falas) não pediria outro.
  def falas_da_agente?(call)
    meta = call.meta.to_h
    call.terminal? && meta[Waha::Ligacoes::Ia::Atendimento::MARCA].present? && meta[Waha::Ligacoes::Ia::Ligacao::FALAS].present?
  end
end
