# frozen_string_literal: true

# #3719, "Só enquanto zerado": salvar a configuração `AUTONOMIA_PRECOS_DOS_AGENTES` com o preço de um agente saindo do
# 0 passa os planos de preço 0 daquele agente para o preço da instalação (`PlanosDeAgente::SaidaDoZero`). Roda no
# `after_save`, na mesma transação do save: se a gravação dos planos falhar, a configuração também não muda.
# As outras configurações da instalação não passam daqui.
module Autonomia::PrecosDosAgentesNaConfig
  extend ActiveSupport::Concern

  included do
    after_save :autonomia_saida_do_zero, if: -> { name == Autonomia::PrecosDosAgentes::CONFIG && saved_change_to_serialized_value? }
  end

  private

  def autonomia_saida_do_zero
    antes = serialized_value_before_last_save
    Autonomia::PlanosDeAgente::SaidaDoZero.aplicar(antes: antes && antes[:value], depois: value)
  end
end
