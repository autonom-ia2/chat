# A FORMA DA PLACA E DO CHASSI na cotação do Seguro Auto Justos (#3273, T12 correção 2), conferida no pedido, antes de
# qualquer chamada: placa ou chassi fora da forma vira `dados_da_cotacao_auto` com o campo em `faltando`, e nunca uma
# consulta à Justos que voltaria 4xx. Sem regex: tamanho e o tipo de cada posição. Recebe o valor já normalizado (só
# letras maiúsculas e dígitos, `VeiculoDoAuto.so_letras_e_digitos`).
module Autonomia::Agents::Tools::Native::SeguroAuto::IdentificadorDoVeiculo
  LETRAS = ('A'..'Z').to_set.freeze
  DIGITOS = ('0'..'9').to_set.freeze
  TAMANHO_DA_PLACA = 7
  TAMANHO_DO_CHASSI = 17
  # O chassi (VIN, ISO 3779) não usa I, O nem Q, para não confundir com 1 e 0.
  FORA_DO_CHASSI = %w[I O Q].to_set.freeze

  module_function

  # Placa antiga (ABC1234) ou Mercosul (ABC1D23): três letras, um dígito, letra ou dígito e dois dígitos.
  def placa?(placa)
    placa.length == TAMANHO_DA_PLACA && todos?(placa[0, 3], LETRAS) && DIGITOS.include?(placa[3]) &&
      (LETRAS.include?(placa[4]) || DIGITOS.include?(placa[4])) && todos?(placa[5, 2], DIGITOS)
  end

  def chassi?(chassi)
    chassi.length == TAMANHO_DO_CHASSI && chassi.each_char.none? { |caractere| FORA_DO_CHASSI.include?(caractere) }
  end

  def todos?(trecho, conjunto)
    trecho.each_char.all? { |caractere| conjunto.include?(caractere) }
  end
end
