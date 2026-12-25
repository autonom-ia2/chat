# O texto comprido dentro de uma leitura da conta (#4082, termo 1.7): um e-mail inteiro, uma nota grande, uma planilha.
#
# Antes o campo comprido sumia da lista, e pedido por nome sumia também quando passava do teto do item, sem aviso: o Guia
# respondia como se o e-mail estivesse vazio. Agora o texto chega marcado, e quem lê pede o resto.
#
# - na lista: só o começo, com o tamanho (um começo maior quando o campo foi pedido em `campos`);
# - no registro de um só: inteiro, em partes (`EmPartes`);
# - resposta que não é JSON (planilha exportada): idem, com quantas linhas o texto tem ao todo.
class Autonomia::Guide::TextosLongos
  # O começo que basta para saber do que o texto trata, sem tomar o lugar dos outros itens da lista.
  COMECO = 300
  # O começo do campo pedido. Contado como o JSON escreve (`custo`), para caber num item (`Resumo::MAX_TEXTO_DE_ITEM`) com o
  # id e a marca: um e-mail cheio de quebras de linha e aspas passava do teto, e o campo caía inteiro.
  PARTE = 4_400
  DOIS_CARACTERES = "\"\\\n\r\t".freeze

  NOTA = ' [NOTA INTERNA, não repita: há texto que não veio inteiro, marcado "só o começo". Para ler inteiro, repita esta ' \
         'leitura com `item` (o id) e `campos` (só o campo do texto). Se responder antes de ler tudo, diga à pessoa até onde leu.]'.freeze

  # `reler`: a resposta é de uma leitura, que dá para repetir. A de uma ação também passa por aqui, e "repita" ali faria a
  # ação de novo: ela leva só a marca, sem o aviso.
  def initialize(parte: nil, reler: false)
    @parte = [parte.to_i, 1].max
    @reler = reler
    @cortou = false
  end

  # O aviso de como ler o resto, quando algum texto veio cortado.
  def nota = (NOTA if @cortou && @reler)

  def comeco(texto)
    @cortou = true
    "#{texto.first(COMECO)}… [só o começo de #{texto.length} caracteres]"
  end

  # O campo pedido. Valor que não é texto (o corpo do e-mail em partes, uma lista) vai como JSON quando não cabe inteiro.
  def pedaco(valor)
    texto = valor.is_a?(Hash) || valor.is_a?(Array) ? JSON.generate(valor) : valor
    return valor unless texto.is_a?(String)

    partes = self.class.fatiar(texto, PARTE)
    return valor if partes.size <= 1

    @cortou = true
    "#{partes.first}… [só o começo de #{texto.length} caracteres]"
  end

  # Os pedaços do texto, sempre os mesmos para o mesmo texto, cada um com até `tamanho` no JSON.
  def self.fatiar(texto, tamanho)
    return [texto] if texto.length * 2 <= tamanho

    gasto = 0
    texto.each_char.slice_before { |letra| (gasto += custo(letra)) > tamanho && (gasto = custo(letra)) }.map(&:join)
  end

  def self.custo(letra)
    return 2 if DOIS_CARACTERES.include?(letra)

    letra.ord < 32 ? 6 : 1
  end

  # Texto que não é JSON. `teto` é o da resposta inteira, com a nota.
  def puro(corpo, teto)
    texto = corpo.to_s.dup.force_encoding(Encoding::UTF_8).scrub
    return texto if texto.length <= teto

    tamanho = teto - NOTA_DO_PURO
    partes = (texto.length.to_f / tamanho).ceil
    qual = @parte.clamp(1, partes)
    pedaco = "#{texto[(qual - 1) * tamanho, tamanho]} [parte #{qual} de #{partes}]"
    return pedaco unless @reler

    "#{pedaco} [NOTA INTERNA, não repita: o texto inteiro tem #{texto.lines.size} linhas, contando " \
      'título e cabeçalho. Para ler o resto, repita a leitura com a `parte` seguinte. Se responder antes de ler tudo, diga até onde leu.]'
  end

  # Espaço da nota e da marca da parte em `puro`, com folga para os números.
  NOTA_DO_PURO = 350
end
