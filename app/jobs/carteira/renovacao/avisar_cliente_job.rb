# O lembrete da renovação a um cliente (#4143). Tudo é conferido de novo na hora: a conta pode ter desligado, e o cliente,
# respondido ou renovado, entre a passada e aqui. Sem nova tentativa: a próxima passada da rotina é a nova tentativa.
class Carteira::Renovacao::AvisarClienteJob < ApplicationJob
  Aviso = Carteira::Renovacao::AvisoAoCliente

  queue_as :scheduled_jobs
  sidekiq_options retry: false

  def perform(account_id, contact_id)
    config = Carteira::RenovacaoConfig.find_by(account_id: account_id)
    return unless Aviso.ligado?(config) && Aviso.hora_de_mandar?(config.account)

    mensagem = Aviso::Avisar.new(config, contact_id).call
    Rails.logger.info("[carteira][renovacao] lembrete conta=#{account_id} mensagem=#{mensagem.id}") if mensagem
  end
end
