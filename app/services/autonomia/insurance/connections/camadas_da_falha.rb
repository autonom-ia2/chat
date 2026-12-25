# AS CAMADAS TAMBÉM NO ERRO (#3955). A falha no login chega ao `Sync` como exceção, que só gravava `last_failure`:
# os "Detalhes para o suporte" ficavam todos em "Ainda não conferido", ou mostravam as camadas da checagem anterior.
#
# A falha classificada prova duas coisas: o serviço respondeu, e em que camada quebrou. Quebrou no acesso? As
# seguintes ninguém olhou. Quebrou depois dele? Vale o que ESTA checagem já tinha provado (`provadas`), nunca o que
# está gravado na linha: outra sincronização pode ter escrito ali no meio.
module Autonomia::Insurance::Connections::CamadasDaFalha
  # As que o adapter separa (`autonomia-adapters`, `src/core/failure.ts`), na ordem em que dependem uma da outra.
  CAMADAS = %w[runtime platform_auth insurer_auth product_support risk].freeze
  # Falha até aqui: as camadas seguintes ninguém olhou.
  ATE_O_ACESSO = %w[runtime platform_auth].freeze

  # O que vai para `metadata`: a falha (já sanitizada) e as camadas. Só Hash é diagnóstico: um adapter que mandasse
  # texto no lugar viraria `last_failure` String, e a tela e o healthcheck leem chaves dele.
  def self.diagnostico(falha, provadas)
    falha = nil unless falha.is_a?(Hash) && falha.present?
    { 'last_failure' => falha, 'layers' => de(falha.to_h['layer'], provadas) }
  end

  # Sem classificação (um tempo esgotado, por exemplo), ficam só as que esta checagem provou. Sem nenhuma, todas "não
  # conferidas", e nunca `nil`: a tela antiga esconde o painel inteiro quando não há camadas.
  def self.de(camada, provadas)
    desta = CAMADAS.index_with('unknown').merge(provadas.is_a?(Hash) ? provadas : {})
    return desta unless CAMADAS.include?(camada)

    desta = CAMADAS.index_with('unknown') if ATE_O_ACESSO.include?(camada)
    desta.merge('runtime' => 'ok', camada => 'failed')
  end
end
