# A cada minuto, encerra a conversa por voz do Guia que ficou sem batimento (#4086): a aba fechou, a bateria acabou ou a
# rede caiu, e o navegador não avisou.
class Autonomia::Guide::VozesVigiaJob < ApplicationJob
  queue_as :scheduled_jobs

  # Quatro batimentos perdidos.
  SEM_BATIMENTO = 1.minute

  def perform
    paradas = ::Autonomia::Guide::SessaoDeVoz.por_encerrar.where(batimento_em: ...SEM_BATIMENTO.ago)
    ::Autonomia::Guide::SessaoDeVoz.tirar_do_ar(paradas, motivo: 'sem_sinal')
    # Lidas depois de mudar o estado: a que voltou a dar sinal nesse meio-tempo continua aberta e fica de fora.
    paradas.encerrando.pluck(:id).each { |id| ::Autonomia::Guide::EncerrarVozJob.perform_later(id) }
  end
end
