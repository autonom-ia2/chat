# Os códigos que a Justos devolve ao nosso cliente HTTP (#3273). São os valores de `motivo` do acesso
# (Autonomia::Agents::AcessoDaSeguradora) e os códigos de erro do cliente. Só constantes.
# - NAO_ENCONTRADO: placa, chassi ou CPF que a Justos não achou (404 na consulta do veículo ou da pessoa);
# - VEICULO_MODIFICADO: veículo com modificação, que a Justos não segura (HTTP 450 `vehicle_has_modifications`).
module Autonomia::Seguradoras::Justos::Codigos
  ACESSO_RECUSADO = 'acesso_recusado'.freeze
  PEDIDO_INVALIDO = 'pedido_invalido'.freeze
  INDISPONIVEL = 'indisponivel'.freeze
  NAO_ENCONTRADO = 'nao_encontrado'.freeze
  VEICULO_MODIFICADO = 'veiculo_modificado'.freeze
  TODOS = [ACESSO_RECUSADO, PEDIDO_INVALIDO, INDISPONIVEL, NAO_ENCONTRADO, VEICULO_MODIFICADO].freeze
end
