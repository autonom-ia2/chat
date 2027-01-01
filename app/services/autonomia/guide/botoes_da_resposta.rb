# Os botões e a lista do que ele anotou, que acompanham a resposta do Guia, escritos por ele na própria resposta (#4082).
#
# O botão da tela e o link do artigo saíam só de ferramenta: o modelo já sabia o que responder e gastava uma ou duas idas
# (4 a 5 segundos cada) apenas para pôr o botão. Agora ele diz quais são junto com o texto, e a conferência é a mesma, a
# das ferramentas: a tela existe, abre para o perfil de quem pergunta, e o id veio de uma leitura.
#
# O botão que não passa na conferência não aparece; a resposta segue.
class Autonomia::Guide::BotoesDaResposta
  TELA = ::Autonomia::Agents::Tools::Native::GuiaTela
  CENTRAL = ::Autonomia::Agents::Tools::Native::GuiaCentral

  class << self
    # O formato da resposta do Guia: o de sempre, com `telas`, `artigos` e `anotacoes` depois dos campos que já existiam.
    def schema
      @schema ||= begin
        base = ::Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA[:schema]
        { name: 'autonomia_guide_answer',
          schema: base.merge(properties: base[:properties].merge(telas: telas, artigos: artigos, anotacoes: anotacoes),
                             required: base[:required] + %w[telas artigos anotacoes]) }.freeze
      end
    end

    private

    def telas
      campos = TELA.params.index_by { |campo| campo['name'] }
      { type: 'array', description: sobre_as_telas,
        items: { type: 'object', additionalProperties: false, required: campos.keys,
                 properties: campos.transform_values { |campo| { type: tipo(campo), description: campo['description'] } } } }
    end

    def tipo(campo) = campo['required'] == false ? %w[string null] : 'string'

    def sobre_as_telas
      'As telas que a pessoa abre pelos botões abaixo da resposta: uma para cada parte da pergunta que tem tela, na ordem ' \
        "da resposta, até #{::Autonomia::Guide::Contexto::MAX_ITENS}, sem repetir. É daqui que o botão sai: não chame " \
        '`mostrar_tela` para isso. Se ela falou de UM registro, use a tela dele, e não a da lista. O id precisa ter vindo de ' \
        'uma leitura feita NESTA pergunta (ou do que a pessoa está vendo): se você só o conhece da conversa, leia o ' \
        'registro antes de responder, senão o botão não aparece. ' \
        "As telas de um registro: #{::Autonomia::Guide::Telas.padrao.de_registro.join('; ')}. Lista vazia " \
        'quando nenhuma tela ajuda.'
    end

    def artigos
      { type: 'array', items: { type: 'string' },
        description: 'As referências ("02-04") dos artigos da Central de Ajuda que explicam o que você respondeu, para o ' \
                     'link "Ler o artigo". Só artigo cujo texto você leu nesta pergunta, por busca ou por `ref`: não chame ' \
                     '`ler_da_central` de novo só para o link aparecer. Lista vazia quando nenhum foi usado.' }
    end

    def anotacoes
      { type: %w[string null], enum: [*::Autonomia::Guide::Memoria::PARTES, nil],
        description: 'Põe embaixo da resposta a lista do que está em "O QUE VOCÊ JÁ SABE", com botões para corrigir e apagar: a ' \
                     'da empresa, a da pessoa ou tudo. É para quando ela quer ver ou arrumar o que você sabe ou lembra. A ' \
                     'lista já mostra os dados: não os repita, só diga em uma ou duas frases o que é aquilo e que, se algo ' \
                     'estiver errado, é só tocar no lápis (na parte da empresa, o lápis só aparece para administrador). Null ' \
                     'quando ela pergunta de um dado só, quando já disse o que mudar ou apagar (faça na hora) e quando não há ' \
                     'nada anotado: aí diga isso e chame a pessoa para contar, que você anota.' }
    end
  end

  # `resposta`: o que o modelo devolveu, já como hash. `operador`: o `Contexto` do turno, onde os botões ficam.
  def initialize(resposta, agente:, operador:)
    @resposta = resposta.to_h
    @agente = agente
    @operador = operador
  end

  def montar
    return if @resposta['reply'].to_s.strip.empty?

    Array(@resposta['telas']).grep(Hash).each { |tela| chamar(TELA, tela) }
    Array(@resposta['artigos']).each { |ref| chamar(CENTRAL, 'ref' => ref.to_s) if leu_o_artigo?(ref) }
    @operador.mostrar_anotacoes(@resposta['anotacoes'])
  rescue StandardError => e
    # Um botão a menos nunca tira a resposta da pessoa.
    Rails.logger.warn("[autonomia][guide][botoes] agent=#{@agente&.id} #{e.class}")
  end

  private

  # O texto do artigo veio de uma ferramenta neste turno, pela busca ou pelo `ref`. Estar na lista da busca não basta.
  def leu_o_artigo?(ref)
    titulo = CENTRAL.cabecalho(::Autonomia::CentralDeAjuda::Leitura.ref_de(ref.to_s.strip))
    @operador.saidas.any? { |saida| saida.include?(titulo) }
  end

  def chamar(ferramenta, params) = ferramenta.new(agent: @agente, params: params.compact, operador: @operador).call
end
