# O gatilho da versão de voz preparada (#3729, Voz::Preparo): salvou a instrução, o andaime, o config (onde moram a
# regra das ligações e o modelo de ramo) ou ligou o agente, enfileira a preparação. O Preparo decide se o agente prepara e se o hash é
# novo; salvar sem mudar o que a voz lê não enfileira nada. O que não passa pelo salvar (a volta de versão por SQL, por
# exemplo) a ligação pega, de forma preguiçosa (Preparo.na_ligacao).
module Autonomia::Agents::PreparoDaVoz
  extend ActiveSupport::Concern

  CAMPOS = %w[instruction scaffold config status enabled].freeze

  included do
    after_commit :preparar_a_voz, on: %i[create update], if: -> { saved_changes.keys.intersect?(CAMPOS) }
  end

  private

  # Em sombra, a preparação nunca derruba o salvar nem os outros after_commit do agente (o histórico da instrução):
  # uma falha (Redis, fila) fica no log e no rastreador, e a ligação enfileira depois.
  def preparar_a_voz
    Autonomia::Agents::Voz::Preparo.enfileirar(self) if Autonomia::Agents::Voz::Preparo.prepara?(self)
  rescue StandardError => e
    Rails.logger.error("[voz][preparo] gatilho agent=#{id} erro=#{e.class}")
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end
end
