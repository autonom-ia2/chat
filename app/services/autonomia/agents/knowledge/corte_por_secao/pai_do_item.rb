# #3536 — o trecho da seção que contém cada item (`trecho_da_secao`): o primeiro trecho da seção cujo texto tem o item
# inteiro, como sempre foi. A busca é uma só por texto de item, no texto da seção inteira de uma vez (String#byteindex, em
# C), e o item repetido reaproveita a resposta do primeiro: antes cada item corria os trechos da seção um a um, mil
# fileiras, mil voltas em Ruby. O item que atravessa a divisa entre dois trechos da seção fica sem ele: a busca devolve o
# próprio item, que tem o texto inteiro.
class Autonomia::Agents::Knowledge::CortePorSecao::PaiDoItem
  # Entre um trecho e outro, para o item não ser achado juntando o fim de um com o começo do seguinte.
  DIVISA = "\u0000".freeze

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

  def trecho_com(nucleo)
    posicao = @texto.byteindex(nucleo)
    posicao && @fins.bsearch_index { |fim| fim > posicao }
  end
end
