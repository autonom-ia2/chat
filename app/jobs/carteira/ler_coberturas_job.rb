# A leitura das coberturas do PDF de um seguro (#4030; Carteira::Coberturas::Ler). Recebe só o id: nada do PDF nem do
# segurado entra na fila. Quem põe na fila é Carteira::Coberturas.pedir.
class Carteira::LerCoberturasJob < ApplicationJob
  queue_as :low
  # A IA fora do ar: tenta de novo sozinho e desiste sem barulho; a rotina pede de novo no dia seguinte.
  retry_on(Carteira::Leitor::Campos::Falhou, wait: 2.minutes, attempts: 3) do |job, erro|
    Rails.logger.warn("[carteira][coberturas] apolice=#{job.arguments.first} desistiu #{erro.message}")
  end

  def perform(apolice_id)
    apolice = Carteira::Apolice.find_by(id: apolice_id)
    Carteira::Coberturas::Ler.new(apolice).call if apolice
  end
end
