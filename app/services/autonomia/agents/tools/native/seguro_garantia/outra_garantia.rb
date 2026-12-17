# O QUE DIFERENCIA UMA GARANTIA DE OUTRA DO MESMO DOCUMENTO (#3967), escrito pelo modelo: "lote 2", "Lote 02" e "Lote nº 2 - pintura" são
# o mesmo; "lote 1A" e "lote 1 B", "SP-01" e "RJ 01", ou "Campinas/SP" e "Santos/SP", não. Dois nomes para o mesmo lote deixariam emitir
# duas apólices, e o mesmo nome para dois lotes daria ao segundo o certificado do primeiro.
#
# Com número, contam os números, o nome logo antes deles ("UBS 01"), as letras soltas e as siglas de duas letras: o resto é descrição. Sem
# número, contam as letras soltas ("lote A") ou, sem elas, o nome todo.
module Autonomia::Agents::Tools::Native::SeguroGarantia::OutraGarantia
  # Não dizem qual é a garantia.
  COMUNS = %w[DE DO DA DOS DAS EM NA NO AO OS AS UM UMA COM PARA LOTE LOTES ITEM ITENS GRUPO NUM NUMERO].freeze

  module_function

  # -> "SP-1", para "Lote SP-01"
  def comparavel(texto)
    pedacos = pedacos_de(texto)
    contam = pedacos.any? { |pedaco| numero?(pedaco) } ? com_numero(pedacos) : sem_numero(pedacos)
    (contam.presence || pedacos).map { |pedaco| sem_zeros(pedaco) }.join('-')
  end

  # "Lote SP-01" -> ["LOTE", "SP", "01"]: sem acento nem pontuação, e as letras separadas dos números.
  def pedacos_de(texto)
    limpo = texto.to_s.unicode_normalize(:nfd).delete("\u0300-\u036f'’").upcase.tr('^A-Z0-9', ' ')
    limpo.split.flat_map { |palavra| palavra.each_char.chunk_while { |uma, outra| numero?(uma) == numero?(outra) }.map(&:join) }
  end

  def com_numero(pedacos)
    vizinhos(pedacos).filter_map do |antes, pedaco, depois|
      pedaco if numero?(pedaco) || ((pedaco.length <= 2 || numero?(depois)) && !solta?(antes, pedaco, depois))
    end
  end

  # O "N" antes de um número é o de "nº", e o "E" entre dois números é o de "1 e 2".
  def solta?(antes, pedaco, depois)
    return true if COMUNS.include?(pedaco)

    numero?(depois) && (pedaco == 'N' || (pedaco == 'E' && numero?(antes)))
  end

  def sem_numero(pedacos)
    letras = vizinhos(pedacos).select { |antes, pedaco, depois| pedaco.length == 1 && !entre_palavras?(antes, pedaco, depois) }
    letras.pluck(1).presence || (pedacos - COMUNS)
  end

  # O "E" de "obras e serviços"; em "lote E", é a letra.
  def entre_palavras?(antes, pedaco, depois)
    pedaco == 'E' && antes.present? && depois.present? && COMUNS.exclude?(antes)
  end

  def vizinhos(pedacos)
    [nil, *pedacos, nil].each_cons(3)
  end

  def numero?(pedaco)
    pedaco.to_s[0].to_s.between?('0', '9')
  end

  def sem_zeros(pedaco)
    pedaco.each_char.drop_while { |letra| letra == '0' }.join.presence || '0'
  end
end
