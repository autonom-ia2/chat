# O que o Guia diz a quem espera, escrito por ele junto de cada ferramenta (#4082). Antes de usar uma, o modelo às vezes
# escrevia uma frase para a pessoa e às vezes não: em perguntas parecidas, uma falava em 4 segundos e a outra ficava 35 sem
# dizer nada. Como campo da ferramenta, ela vem sempre, nas palavras dele.
module Autonomia::Guide::FalaNaFerramenta
  CAMPO = 'fala'.freeze
  MAX = 200
  PROPRIEDADE = {
    'type' => 'string',
    'description' => 'O que a pessoa lê na hora, enquanto espera: uma frase curta, no idioma dela, sobre o que você vai olhar ou ' \
                     'mudar e para quê. Quando várias chamadas saem juntas, a primeira leva a frase e as outras vão com "".'
  }.freeze

  module_function

  # A ferramenta como o modelo a vê, com a fala antes dos campos dela. A busca na internet é da OpenAI e não tem campos.
  def em(ferramenta)
    return ferramenta unless ferramenta[:type] == 'function'

    parametros = ferramenta[:parameters]
    ferramenta.merge(parameters: parametros.merge(properties: { CAMPO => PROPRIEDADE }.merge(parametros[:properties]),
                                                  required: [CAMPO] + parametros[:required]))
  end

  # `argumentos`: os da chamada, já lidos.
  def de(argumentos) = limpa(argumentos[CAMPO])

  def limpa(frase) = frase.to_s.squish.truncate(MAX).presence
end
