# A rotina da renovação da carteira de seguros (E5, #2898), a cada hora (config/schedule.yml): enfileira um
# Carteira::Renovacao::DaContaJob por conta que já escolheu onde ficam as renovações. A busca dos seguros fica no job
# de cada conta: uma carteira grande não atrasa as outras. De hora em hora porque o dia vira no fuso de cada conta; a
# passada que não acha seguro novo é uma leitura pelo índice e mais nada.
#
# A conta que liga o lembrete ao cliente (#4143) ganha também um Carteira::Renovacao::AvisosDaContaJob, com funil escolhido ou não.
class Carteira::Renovacao::RotinaJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    por_conta(Carteira::RenovacaoConfig.where.not(pipeline_id: nil).where.not(stage_id: nil), Carteira::Renovacao::DaContaJob)
    por_conta(Carteira::RenovacaoConfig.where.not(aviso_ligado_em: nil), Carteira::Renovacao::AvisosDaContaJob)
  end

  private

  def por_conta(configs, job)
    configs.in_batches { |lote| lote.pluck(:account_id).each { |account_id| job.perform_later(account_id) } }
  end
end
