# Refaz o resumo das ligações gravadas dos últimos 7 dias que ainda não têm (#3508): roda quando a conta cola, troca ou
# religa a chave da OpenAI. As ligações seguintes ganham o resumo sozinhas, ao chegar a gravação.
class Waha::Ligacoes::ResumosParadosJob < ApplicationJob
  queue_as :low

  JANELA = 7.days
  FEITOS = %w[pronto fazendo].freeze

  def perform(account_id)
    Call.waha.where(account_id: account_id, created_at: JANELA.ago..).find_each do |call|
      next unless Waha::Ligacoes::Gravacao::GUARDADAS.include?(Waha::Ligacoes::Gravacao.estado(call))
      next if FEITOS.include?(Waha::Ligacoes::Resumo.estado(call))

      Waha::Ligacoes::ResumoJob.perform_later(call.id)
    end
  end
end
