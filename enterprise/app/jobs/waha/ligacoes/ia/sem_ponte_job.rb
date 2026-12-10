# A varredura das ligações da agente de IA que a ponte de voz não levou até o fim (#3606 V8, Ia::SemPonte). A cada
# minuto (config/schedule.yml); sem ligação da agente, são duas consultas vazias.
class Waha::Ligacoes::Ia::SemPonteJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Waha::Ligacoes::Ia::SemPonte.varrer
  end
end
