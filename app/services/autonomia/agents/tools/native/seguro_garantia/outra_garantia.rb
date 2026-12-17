# O QUE DIFERENCIA UMA GARANTIA DE OUTRA DO MESMO DOCUMENTO (#3967), escrito pelo modelo: "lote 2", "Lote 02" e "Lote nº 2" são o mesmo;
# "lote 1A" e "lote 1 B", ou "SP-01" e "RJ 01", não. Dois nomes para o mesmo lote deixariam emitir duas apólices, e o mesmo nome para
# dois lotes daria ao segundo o certificado do primeiro.
#
# Contam os números, o que vem colado neles, as letras soltas e as siglas de duas letras; sem nenhum, conta o texto todo.
module Autonomia::Agents::Tools::Native::SeguroGarantia::OutraGarantia
  # As palavras curtas, ou que vêm coladas no número ("lote1"), e não dizem qual é a garantia.
  COMUNS = %w[DE DO DA EM NA NO AO OS AS UM LOTE LOTES ITEM ITENS GRUPO NUM].freeze

  module_function

  # -> "SP-1", para "Lote SP-01"
  def comparavel(texto)
    pedacos = texto.to_s.unicode_normalize(:nfd).delete("\u0300-\u036f").upcase.split.flat_map { |palavra| pedacos_da(palavra) }
    contam = pedacos.each_index.select { |indice| conta?(pedacos, indice) }.map { |indice| pedacos[indice].first }
    (contam.presence || pedacos.map(&:first)).map { |pedaco| sem_zeros(pedaco) }.join('-')
  end

  # "SP-01" -> [["SP", true], ["01", true]]: sem pontuação, as letras separadas dos números, e se a palavra tem número.
  def pedacos_da(palavra)
    partes = palavra.tr('^A-Z0-9', ' ').split.flat_map do |parte|
      parte.each_char.chunk_while { |uma, outra| numero?(uma) == numero?(outra) }.map(&:join)
    end
    partes.map { |parte| [parte, partes.any? { |outra| numero?(outra) }] }
  end

  def conta?(pedacos, indice)
    pedaco, com_numero = pedacos[indice]
    return true if numero?(pedaco)
    return false if COMUNS.include?(pedaco) || (pedaco.length > 2 && !com_numero)

    !ligacao?(pedacos, indice)
  end

  # O "N" antes de um número é o de "nº", e o "E" entre dois números é o de "1 e 2"; nos outros lugares, são do nome.
  def ligacao?(pedacos, indice)
    return false unless numero?(pedacos[indice + 1]&.first)

    pedacos[indice].first == 'N' || (pedacos[indice].first == 'E' && indice.positive? && numero?(pedacos[indice - 1].first))
  end

  def numero?(pedaco)
    pedaco.to_s[0].to_s.between?('0', '9')
  end

  def sem_zeros(pedaco)
    pedaco.each_char.drop_while { |letra| letra == '0' }.join.presence || '0'
  end
end
