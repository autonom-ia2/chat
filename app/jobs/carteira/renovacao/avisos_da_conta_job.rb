# Os lembretes da renovação de UMA conta (#4143), na passada de hora em hora da rotina (Carteira::Renovacao::RotinaJob).
# Confere os que já saíram e, no horário da conta, enfileira um Carteira::Renovacao::AvisarClienteJob por cliente, um por
# minuto: muitas mensagens de uma vez fazem o WhatsApp barrar o número. O que não couber nesta passada entra na próxima, e
# cada momento tem dias para sair (AvisoAoCliente::MARCOS). Quem ainda tem de esperar não toma a vaga dos seguintes.
# Na primeira passada do dia, pede de novo à Meta o modelo que falta:
# um pedido que falhou não deixa a conta parada.
class Carteira::Renovacao::AvisosDaContaJob < ApplicationJob
  Aviso = Carteira::Renovacao::AvisoAoCliente
  POR_PASSADA = 60

  queue_as :scheduled_jobs
  sidekiq_options retry: false

  def perform(account_id)
    config = Carteira::RenovacaoConfig.find_by(account_id: account_id)
    return unless Aviso.ligado?(config)

    Aviso::Conferir.new(config.account).call
    Aviso::PedirAutorizacao.recolher(config)
    enfileirar(config) if Aviso.hora_de_mandar?(config.account)
  end

  private

  def enfileirar(config)
    caixa = Aviso.caixa(config)
    return if caixa.nil? || Aviso.caiu?(caixa)

    Carteira::Renovacao::ModelosDoAvisoJob.perform_later(config.account_id) if primeira_do_dia?(config) && Aviso::Modelos.falta_pedir?(caixa)
    prontas(config, caixa).each_with_index do |vez, minuto|
      Carteira::Renovacao::AvisarClienteJob.set(wait: minuto.minutes).perform_later(config.account_id, vez.contact_id)
    end
  end

  def prontas(config, caixa)
    vezes = Aviso::Destinatarios.new(config).call.lazy
    vezes.reject { |vez| Aviso::Envio.new(caixa, vez.apolices.first.contact, vez).espera? }.first(POR_PASSADA)
  end

  def primeira_do_dia?(config)
    Time.current.in_time_zone(Aviso.fuso(config.account)).hour == Aviso::HORAS.first
  end
end
