# O que uma chamada entrega aos parâmetros do método chamado (#4167):
#
#   def update = corpo(*CAMPOS)
#   def corpo(*campos) = params.permit(*campos)
#
# O `permit` mora em `corpo`, e os campos, em quem chama. Sem ligar um ao outro, a ação saía sem campo nenhum e o Guia
# recusava o pedido certo. Só a posição importa: o argumento nomeado fica de fora, e o que não dá para ler fica sem valor
# (o formato sai parcial).
module Autonomia::Guide::Formatos::Recebidos
  Filtros = ::Autonomia::Guide::Formatos::Filtros

  module_function

  # Os valores passados, na ordem; nil quando um splat não se resolve, porque aí nem a posição se sabe.
  def da_chamada(node, escopo)
    (node.arguments&.arguments || []).flat_map do |argumento|
      valores = Filtros.espalhar(argumento, escopo)
      return nil if argumento.is_a?(Prism::SplatNode) && valores.first.is_a?(Filtros::Dinamico)

      valores
    end
  end

  # { nome do parâmetro => valor }, dos obrigatórios e do `*resto`. O opcional fica sem valor de propósito: o `Espiao` roda o
  # método com o padrão dele e, no canal da caixa, uma vez por tipo (`Canais`); aqui os campos de todos os canais se
  # misturariam.
  def por_nome(definicao, valores)
    parametros = definicao.parameters
    return {} if valores.nil? || parametros.nil? || parametros.posts.any? || parametros.keywords.any?

    obrigatorios = parametros.requireds.map { |parametro| parametro.try(:name) }
    recebidos = obrigatorios.zip(valores).to_h.compact
    resto = parametros.rest.try(:name)
    recebidos[resto] = valores.drop(obrigatorios.size + parametros.optionals.size) if resto
    recebidos
  end
end
