# A chave da pessoa está guardada e falta o crédito, ou a OpenAI não respondeu (#4087, `Onboarding::Chave::Etapa`). Confere
# sozinho até servir, e liga o agente: na primeira meia hora de perto, na primeira semana de hora em hora, e depois uma vez
# por dia, enquanto o pedido dela estiver de pé.
class Onboarding::ConferirChaveJob < ApplicationJob
  PERTO = 2.minutes

  queue_as :low

  def perform(account_id, desde)
    account = Account.find_by(id: account_id)
    etapa = Onboarding::Chave::Etapa.new(account) if account
    return unless espera?(etapa, desde)

    conferir(etapa, account)
    self.class.set(wait: ate_a_proxima(desde)).perform_later(account_id, desde) if espera?(etapa, desde)
  end

  private

  # Com a flag desligada só resolve o que não depende dela (`Etapa#pendente?`); o agente espera a flag voltar. Uma falha também
  # não encerra a espera, porque ninguém mais pediria por ela.
  def conferir(etapa, account)
    etapa.conferir(sozinho: true) if etapa.espera || etapa.pendente?
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end

  def espera?(etapa, desde)
    etapa.present? && etapa.desde == desde
  end

  def ate_a_proxima(desde)
    faz = Time.current - Time.zone.at(desde)
    return PERTO if faz < 30.minutes

    faz < 7.days ? 1.hour : 1.day
  end
end
