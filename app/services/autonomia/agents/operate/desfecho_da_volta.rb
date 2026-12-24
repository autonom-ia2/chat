# O agente voltou para dar a resposta que ficou devendo sobre o seguro (#4148): ela responde mesmo? Quem diz é o modelo, num campo fechado da
# própria resposta. Só a que não responde nada fica sem sair: ele tenta mais uma vez no mesmo turno (`InsistirNaVolta`), e depois o turno
# cala (`VoltaDoSeguro`). A que responde uma parte, ou diz que não deu para confirmar, sai, e a equipe completa. "Isso não aparece na sua
# apólice", com ela lida, é resposta inteira.
#
# QUANDO A RESPOSTA ESTÁ NO SEGURO, ELE CONSULTA ANTES DE FALAR (`ferramenta`): a volta existe porque o seguro mudou, e a resposta tirada só
# da conversa repete o "não consegui confirmar" de antes.
class Autonomia::Agents::Operate::DesfechoDaVolta
  CAMPO = 'desfecho_da_volta'.freeze
  RESPONDEU = 'respondeu'.freeze
  COM_A_EQUIPE = 'com_a_equipe'.freeze
  NAO_RESPONDEU = 'nao_respondeu'.freeze
  # O motivo do silêncio quando nem a segunda ida respondeu.
  NEM_DE_NOVO = 'nao_respondeu_de_novo'.freeze
  FERRAMENTA = 'seguros_do_cliente'.freeze
  VALORES = [RESPONDEU, COM_A_EQUIPE, NAO_RESPONDEU].freeze
  PROPRIEDADE = {
    type: 'string', enum: VALORES,
    description: 'O que a sua `reply` faz com a pergunta que ficou aberta: `respondeu` se ela traz a resposta inteira, diz que a apólice, ' \
                 'que foi lida, não traz aquilo, entrega o que a pessoa pediu, pergunta o que só ela sabe (de qual carro ela fala) ou é ' \
                 'só o sinal de silêncio porque ela já ouviu a resposta; `com_a_equipe` se responde só uma parte, ou se não deu para ler ' \
                 'ou confirmar na apólice e a equipe vai ver; ' \
                 '`nao_respondeu` se não faz nada disso (recusa, foge da pergunta ou comenta o aviso). Preencha sempre.'
  }.freeze

  # O que o modelo declarou, ou nil quando a IA falhou.
  attr_reader :valor

  # insiste: pedir a resposta mais uma vez no mesmo turno. consulta: a resposta está no seguro.
  def initialize(insiste: true, consulta: true)
    @insiste = insiste
    @consulta = consulta
  end

  def schema(base)
    formato = base[:schema]
    { name: "#{base[:name]}_volta",
      schema: formato.merge(properties: formato[:properties].merge(CAMPO.to_sym => PROPRIEDADE), required: formato[:required] + [CAMPO]) }
  end

  # A que o modelo chama na primeira ida, quando ela está entre as do agente (`ResponsesClient#create_with_tool_executor`).
  def ferramenta(oferecidas) = (FERRAMENTA if @consulta && Array(oferecidas).pluck(:name).include?(FERRAMENTA))

  # resposta: o hash do modelo, ou nil quando a IA falhou.
  def ler(resposta)
    @valor = resposta[CAMPO] if resposta && VALORES.include?(resposta[CAMPO])
  end

  def recusado? = @valor == NAO_RESPONDEU

  def com_a_equipe? = @valor == COM_A_EQUIPE

  # A resposta só com as opções (`interacao`) também é resposta.
  def insistir?(resposta)
    @insistiu = @insiste && (recusado? || (resposta['reply'].blank? && resposta['interacao'].blank?))
  end

  def insistiu? = @insistiu == true
end
