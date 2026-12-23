# O QUE DIFERENCIA UMA GARANTIA DE OUTRA DO MESMO DOCUMENTO (#3967), escrito pelo modelo: "lote 2", "Lote 02" e "Lote nº 2 - pintura" são
# o mesmo; "lote 1A" e "lote 1 B", "SP-01" e "RJ 01", ou "Campinas/SP" e "Santos/SP", não. Dois nomes para o mesmo lote deixariam emitir
# duas apólices, e o mesmo nome para dois lotes daria ao segundo o certificado do primeiro.
#
# Com número, contam os números, o nome logo antes deles ("UBS 01"), as letras soltas e as siglas de duas letras: o resto é descrição. Sem
# número, conta o nome todo, sem o que só liga as palavras.
module Autonomia::Agents::Tools::Native::SeguroGarantia::OutraGarantia
  # Não dizem qual é a garantia.
  COMUNS = %w[DE DO DA DOS DAS EM NA NO AO OS AS OU UM UMA COM PARA LOTE LOTES ITEM ITENS GRUPO].freeze
  # Antes do número, só o anunciam: "UBS nº 01" é "UBS 01".
  NUMERAIS = %w[N NO NUM NUMERO].freeze
  LIGACAO = %w[A E O].freeze
  # No número do documento.
  SO_LIGAM = %w[DE DO DA].freeze
  SIGLA = 3

  module_function

  # -> "SP-1", para "Lote SP-01"
  def comparavel(texto)
    pedacos = pedacos_de(texto)
    contam = pedacos.any? { |pedaco| numero?(pedaco) } ? com_numero(pedacos) : sem_numero(pedacos)
    (contam.presence || pedacos).map { |pedaco| sem_zeros(pedaco) }.join('-')
  end

  # O nome inteiro, com a descrição que a chave deixa de fora: "lote 1" e "garantia adicional do lote 1" têm a mesma chave.
  def mesmo_nome?(*textos)
    textos.map { |texto| (pedacos_de(texto) - COMUNS - NUMERAIS).map { |pedaco| sem_zeros(pedaco) } }.uniq.one?
  end

  # Duas cotações com a mesma chave são mesmo a mesma garantia? A chave junta "CT-A-123" e "CT-B-123" (só os números contam) e as judiciais
  # do mesmo processo (#4061): aqui conta o que está escrito, e quem recebe.
  def mesma?(uma, outra)
    duas = [uma, outra].map do |cotacao|
      cotacao.cotacao['garantia'].to_h.merge('segurado' => cotacao.para_emitir.dig('segurado', 'identity'),
                                             'empresa' => cotacao.cotacao['cnpj_da_empresa'])
    end
    duas.map { |garantia| garantia.values_at('modalidade', 'acao', 'segurado', 'empresa').map(&:to_s) }.uniq.one? &&
      mesmo_nome?(*duas.pluck('outra_garantia')) && mesmas_letras?(*duas.pluck('numero_do_documento'))
  end

  # Os dígitos já são os mesmos (a chave). A sigla é parte do número: "OS-123" e "123", ou "CT-A-123" e "CT-B-123", podem ser contratos
  # diferentes. A palavra por extenso é descrição ("Pregão 12/2026" é "12/2026"), a não ser que cada um traga a sua.
  def mesmas_letras?(*numeros)
    siglas, palavras = numeros.map { |numero| letras(numero).partition { |pedaco| pedaco.length <= SIGLA } }.transpose
    siglas.uniq.one? && ((palavras.first - palavras.last).empty? || (palavras.last - palavras.first).empty?)
  end

  def letras(numero)
    (pedacos_de(numero) - NUMERAIS - SO_LIGAM).reject { |pedaco| numero?(pedaco) }
  end

  # "Lote SP-01" -> ["LOTE", "SP", "01"]: sem acento nem pontuação, e as letras separadas dos números.
  def pedacos_de(texto)
    limpo = texto.to_s.unicode_normalize(:nfd).delete("\u0300-\u036f'’").upcase.tr('^A-Z0-9', ' ')
    limpo.split.flat_map { |palavra| palavra.each_char.chunk_while { |uma, outra| numero?(uma) == numero?(outra) }.map(&:join) }
  end

  def com_numero(pedacos)
    [nil, *sem_numerais(pedacos), nil].each_cons(3).filter_map do |antes, pedaco, depois|
      pedaco if numero?(pedaco) || ((pedaco.length <= 2 || numero?(depois)) && !solta?(antes, pedaco, depois))
    end
  end

  # "Pintura e reforma" é "pintura/reforma". A letra sozinha é o nome: "lote A".
  def sem_numero(pedacos)
    (pedacos - COMUNS - LIGACAO).presence || (pedacos - COMUNS)
  end

  def sem_numerais(pedacos)
    [*pedacos, nil].each_cons(2).filter_map { |pedaco, depois| pedaco unless NUMERAIS.include?(pedaco) && numero?(depois) }
  end

  # "A", "E" e "O" só são nome encostados num número só ("lote 1 A"): em "1 e 2" e "pintura e reforma" ligam as palavras. Na dúvida, fora da
  # chave: nome diferente com a mesma chave vai à equipe, e chave diferente para o mesmo lote deixaria emitir duas vezes.
  def solta?(antes, pedaco, depois)
    COMUNS.include?(pedaco) || (LIGACAO.include?(pedaco) && numero?(antes) == numero?(depois))
  end

  def numero?(pedaco)
    pedaco.to_s[0].to_s.between?('0', '9')
  end

  def sem_zeros(pedaco)
    pedaco.each_char.drop_while { |letra| letra == '0' }.join.presence || '0'
  end
end
