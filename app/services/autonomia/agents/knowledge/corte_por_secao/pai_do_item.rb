# #3536 — o trecho da seção que contém cada item (`trecho_da_secao`), achado com o que o corte já sabe enquanto monta: o
# item procura só nos pedaços do próprio parágrafo, a partir do pedaço onde estava o item anterior do mesmo parágrafo (os
# itens vêm na ordem do texto), e olha no máximo ADIANTE pedaços. O trecho é o primeiro grupo que tem o pedaço (o último
# pedaço de um grupo abre o seguinte). Antes a busca corria todos os trechos da seção para cada item: mil fileiras, mil
# buscas na seção inteira.
# O item que atravessa a divisa entre dois pedaços fica sem ele: a busca devolve o próprio item, que tem o texto inteiro.
class Autonomia::Agents::Knowledge::CortePorSecao::PaiDoItem
  ADIANTE = 8

  # `grupos`: os grupos de pedaços da seção, na ordem dos trechos; `inicio`: o índice, na lista final, do primeiro trecho
  # da seção.
  def initialize(grupos, inicio)
    @inicio = inicio
    @grupo_do_pedaco = {}.compare_by_identity
    grupos.each_with_index { |grupo, indice| grupo.each { |pedaco| @grupo_do_pedaco[pedaco] ||= indice } }
    @pedacos = @grupo_do_pedaco.keys.group_by { |pedaco| pedaco[:origem] }
    @cursores = Hash.new(0)
  end

  def ligar(item)
    grupo = grupo_de(item)
    metadata = grupo ? item[:metadata].merge(trecho_da_secao: @inicio + grupo) : item[:metadata]
    item.except(:nucleo, :origem).merge(metadata: metadata)
  end

  private

  def grupo_de(item)
    pedacos = @pedacos.fetch(item[:origem], [])
    cursor = @cursores[item[:origem]]
    achado = (cursor...[cursor + ADIANTE, pedacos.size].min).find { |indice| pedacos[indice][:texto].include?(item[:nucleo]) }
    return if achado.nil?

    @cursores[item[:origem]] = achado
    @grupo_do_pedaco[pedacos[achado]]
  end
end
