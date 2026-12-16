# O que a instalação inteira pode desligar (#3960). O fluxo do Guia (porques.md) e o artigo da Central de Ajuda dizem do
# que dependem no campo `depende_de`; com a chave desligada eles somem, e voltam quando ela volta.
module Autonomia::ChavesDaInstalacao
  RECURSOS = {
    'cotacao' => -> { ::Autonomia::Insurance::Config.master_enabled? },
    'agger' => -> { ::Carteira::Conector.conector_de_verdade? }
  }.freeze

  # Quem não depende de nada está sempre ligado.
  def self.ligada?(recurso)
    RECURSOS.fetch(recurso.presence, -> { true }).call
  end
end
