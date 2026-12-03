# A conferência das caixas WAHA a cada 10 minutos (Waha::Conexoes::Conferencia, #3326). Uma por vez, inclusive na troca de
# versão do painel, quando os dois lados têm o cron.
class Waha::Conexoes::ConferirJob < ApplicationJob
  queue_as :scheduled_jobs

  TRAVA = 'waha:conexoes:conferencia'.freeze
  # Menos que o passo do cron: se o processo cair no meio, a próxima rodada não fica de fora.
  VALIDADE = 8.minutes

  def perform
    return unless Waha::Config.enabled?

    Redis::LockManager.new.with_lock(TRAVA, VALIDADE) { Waha::Conexoes::Conferencia.new.perform }
  end
end
