# AS CAMADAS TAMBÉM NO ERRO (#3955). A falha no login chega ao `Sync` como exceção, que só gravava `last_failure`:
# os "Detalhes para o suporte" ficavam todos em "Ainda não conferido", ou mostravam as camadas da checagem anterior.
#
# A falha classificada prova duas coisas: o serviço respondeu, e em que camada quebrou. Quebrou no acesso? As
# seguintes ninguém olhou. Quebrou depois dele? O que a checagem já provou continua valendo. Sem classificação não se
# sabe nada, e o retrato anterior não vale mais.
module Autonomia::Insurance::Connections::CamadasDaFalha
  # As que o adapter separa (`autonomia-adapters`, `src/core/failure.ts`), na ordem em que dependem uma da outra.
  CAMADAS = %w[runtime platform_auth insurer_auth product_support risk].freeze
  # Falha até aqui: as camadas seguintes ninguém olhou nesta checagem.
  ATE_O_ACESSO = %w[runtime platform_auth].freeze

  # O que vai para `metadata`: a falha (já sanitizada) e as camadas que ela prova. Só Hash é diagnóstico: um adapter
  # que mandasse texto no lugar viraria `last_failure` String, e a tela e o healthcheck leem chaves dele.
  def self.diagnostico(metadata, falha)
    falha = nil unless falha.is_a?(Hash) && falha.present?
    { 'last_failure' => falha, 'layers' => de(metadata['layers'].to_h, falha.to_h['layer']) }
  end

  def self.de(anteriores, camada)
    return nil unless CAMADAS.include?(camada)

    provadas = ATE_O_ACESSO.include?(camada) ? {} : anteriores
    CAMADAS.index_with('unknown').merge(provadas, 'runtime' => 'ok', camada => 'failed')
  end
end
