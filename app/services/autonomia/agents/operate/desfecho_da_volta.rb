# O agente voltou para dar a resposta que ficou devendo sobre o seguro (#4148): ela responde mesmo? Quem diz é o modelo, num campo fechado da
# própria resposta. A que não responde não sai para o cliente: o turno cala (`VoltaDoSeguro`), e quem o acionou tenta de novo.
class Autonomia::Agents::Operate::DesfechoDaVolta
  CAMPO = 'desfecho_da_volta'.freeze
  RESPONDEU = 'respondeu'.freeze
  COM_A_EQUIPE = 'com_a_equipe'.freeze
  NAO_RESPONDEU = 'nao_respondeu'.freeze
  VALORES = [RESPONDEU, COM_A_EQUIPE, NAO_RESPONDEU].freeze
  PROPRIEDADE = {
    type: 'string', enum: VALORES,
    description: 'O que a sua `reply` faz com a pergunta que ficou aberta: `respondeu` se ela traz a resposta (mesmo que a equipe complete o ' \
                 'resto), entrega o que a pessoa pediu ou pergunta o que só ela sabe (de qual carro ela fala); `com_a_equipe` se só diz ' \
                 'que você não achou ou que a equipe responde; `nao_respondeu` se não faz nada disso (recusa, foge da pergunta ou ' \
                 'comenta o aviso). Preencha sempre.'
  }.freeze

  # O que o modelo declarou, ou nil quando a IA falhou.
  attr_reader :valor

  # aceitos: os desfechos que podem sair para o cliente nesta volta.
  def initialize(aceitos)
    @aceitos = aceitos
  end

  def schema(base)
    formato = base[:schema]
    { name: "#{base[:name]}_volta",
      schema: formato.merge(properties: formato[:properties].merge(CAMPO.to_sym => PROPRIEDADE), required: formato[:required] + [CAMPO]) }
  end

  # resposta: o hash do modelo, ou nil quando a IA falhou.
  def ler(resposta)
    @valor = resposta[CAMPO] if resposta && VALORES.include?(resposta[CAMPO])
  end

  def recusado? = @valor.present? && @aceitos.exclude?(@valor)
end
