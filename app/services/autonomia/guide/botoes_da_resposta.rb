# Os botões que acompanham a resposta do Guia, escritos por ele na própria resposta (#4082).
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
    # O formato da resposta do Guia: o de sempre, com `telas` e `artigos` depois dos campos que já existiam, e o jeito de
    # citar um cliente dito no próprio texto.
    def schema
      @schema ||= begin
        base = ::Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA[:schema]
        { name: 'autonomia_guide_answer',
          schema: base.merge(properties: base[:properties].merge(reply: texto, telas: telas, artigos: artigos),
                             required: base[:required] + %w[telas artigos]) }.freeze
      end
    end

    private

    # Quem lê "a Renata esperou dez dias" quer abrir a conversa da Renata ali mesmo, e não procurar qual delas é.
    def texto
      { type: 'string',
        description: 'A resposta, em Markdown. O cliente que você cita pelo nome já é o link da conversa dele, na primeira vez em ' \
                     'que aparece: [Renata Bastos](endereço). O endereço de uma conversa está no CONTEXTO INTERNO. Leia o ' \
                     'conversation_id junto com o que for contar do cliente; sem conversa, só o nome.' }
    end

    def telas
      campos = TELA.params.index_by { |campo| campo['name'] }
      { type: 'array', description: sobre_as_telas,
        items: { type: 'object', additionalProperties: false, required: campos.keys,
                 properties: campos.transform_values { |campo| { type: tipo(campo), description: campo['description'] } } } }
    end

    def tipo(campo) = campo['required'] == false ? %w[string null] : 'string'

    def sobre_as_telas
      'As telas que a pessoa abre pelos botões abaixo da resposta, na ordem dela, até ' \
        "#{::Autonomia::Guide::Contexto::MAX_ITENS}. Para UM registro, a tela dele, com o id lido nesta pergunta ou que está na " \
        'tela da pessoa: sem isso o botão não aparece. A conversa que já tem link no texto só vem aqui quando a pessoa pediu ' \
        'para abri-la. ' \
        "As telas de um registro: #{::Autonomia::Guide::Telas.padrao.de_registro.join('; ')}. Vazia quando nenhuma ajuda."
    end

    def artigos
      { type: 'array', items: { type: 'string' },
        description: 'As referências ("02-04") dos artigos da Central de Ajuda lidos nesta pergunta que explicam a resposta, ' \
                     'para o link "Ler o artigo". Vazia quando nenhum foi usado.' }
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
