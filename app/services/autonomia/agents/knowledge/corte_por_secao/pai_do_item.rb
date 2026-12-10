# #3536 — o trecho da seção que contém cada item (`trecho_da_secao`): o primeiro trecho da seção cujo texto tem o item
# inteiro, como sempre foi. A busca é uma só por texto de item, no texto da seção inteira de uma vez (String#byteindex, em
# C), e o item repetido reaproveita a resposta do primeiro: antes cada item corria os trechos da seção um a um, mil
# fileiras, mil voltas em Ruby. O item que atravessa a divisa entre dois trechos da seção fica sem ele: a busca devolve o
# próprio item, que tem o texto inteiro.
class Autonomia::Agents::Knowledge::CortePorSecao::PaiDoItem
  # Entre um trecho e outro, para o item não ser achado juntando o fim de um com o começo do seguinte.
  DIVISA = "\u0000".freeze
  FIM_DE_LINHA = "\n".freeze

  # `da_secao`: os trechos da seção, na ordem; `inicio`: o índice, na lista final, do primeiro deles.
  def initialize(da_secao, inicio)
    @inicio = inicio
    textos = da_secao.pluck(:text)
    @texto = textos.join(DIVISA)
    fim = -DIVISA.bytesize
    @fins = textos.map { |texto| fim += texto.bytesize + DIVISA.bytesize }
    @achados = {}
  end

  def ligar(item)
    nucleo = item[:nucleo]
    grupo = @achados.key?(nucleo) ? @achados[nucleo] : (@achados[nucleo] = trecho_com(nucleo))
    metadata = grupo ? item[:metadata].merge(trecho_da_secao: @inicio + grupo) : item[:metadata]
    item.except(:nucleo).merge(metadata: metadata)
  end

  private

  # #3536 (2b) — primeiro onde o item é a linha inteira: na planilha, a fileira "Produto: A | Valor: 9" também é o começo
  # de "Produto: A | Valor: 90", de outro grupo. Sem linha inteira em lugar nenhum, a primeira ocorrência, como antes.
  def trecho_com(nucleo)
    posicao = linha_inteira(nucleo) || @texto.byteindex(nucleo)
    posicao && @fins.bsearch_index { |fim| fim > posicao }
  end

  def linha_inteira(nucleo)
    posicao = @texto.byteindex(nucleo)
    while posicao
      return posicao if na_divisa?(posicao.zero? ? nil : @texto.byteslice(posicao - 1, 1)) &&
                        na_divisa?(@texto.byteslice(posicao + nucleo.bytesize, 1).presence)

      posicao = @texto.byteindex(nucleo, posicao + nucleo[0].bytesize)
    end
  end

  def na_divisa?(caractere)
    caractere.nil? || caractere == FIM_DE_LINHA || caractere == DIVISA
  end
end
