# O gatilho da versão de voz preparada (#3729, Voz::Preparo): salvou a instrução, o andaime ou o config (onde moram a
# regra das ligações e o modelo de ramo), enfileira a preparação. O Preparo decide se o agente prepara e se o hash é
# novo; salvar sem mudar o que a voz lê não enfileira nada. O que não passa pelo salvar (a volta de versão por SQL, por
# exemplo) a ligação pega, de forma preguiçosa (Preparo.na_ligacao).
module Autonomia::Agents::PreparoDaVoz
  extend ActiveSupport::Concern

  CAMPOS = %w[instruction scaffold config].freeze

  included do
    after_commit :preparar_a_voz, on: %i[create update], if: -> { saved_changes.keys.intersect?(CAMPOS) }
  end

  private

  def preparar_a_voz
    Autonomia::Agents::Voz::Preparo.enfileirar(self)
  end
end
