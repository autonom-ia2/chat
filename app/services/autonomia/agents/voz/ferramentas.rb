# As ferramentas da agente na ligação (#3530, contrato v1 §4): as que o dono ligou nela (Tools::Bound), no formato da
# Realtime, e quatro que só existem na voz. `executar` nunca levanta: a falha vira texto curto que o modelo lê e trata,
# como no texto. O que a ferramenta manda pelo WhatsApp sai na conversa pelo mesmo `delivery` do atendimento.
#
# Devolve [saída para o modelo, ação para a ponte]: :encerrar (desliga depois que a despedida terminar de tocar) ou nil.
class Autonomia::Agents::Voz::Ferramentas
  ENCERRAR = 'encerrar_ligacao'.freeze
  CHAMAR = 'chamar_alguem_da_equipe'.freeze
  BASE = 'consultar_base'.freeze
  ESCREVER = 'mandar_por_escrito'.freeze
  TRECHOS = 5
  # O que a agente combinou ao desligar (#3606 C1/E4): fica no registro da ligação, e o turno de depois
  # (Voz::DepoisDaLigacaoJob) manda por escrito e, quando depende da equipe, chama a equipe.
  COMBINADO = 'combinado_na_ligacao'.freeze
  DA_EQUIPE = 'combinado_depende_da_equipe'.freeze
  # A marca da mensagem mandada por escrito durante a ligação: o id da ligação.
  MARCA_DO_ENVIO = 'autonomia_escrito_na_ligacao'.freeze

  DA_VOZ = [
    { type: 'function', name: BASE,
      description: 'Busca no material do negócio a resposta para uma dúvida do cliente. Use antes de dizer que não sabe.',
      parameters: { type: 'object', properties: { pergunta: { type: 'string', description: 'A dúvida, em uma frase' } },
                    required: ['pergunta'], additionalProperties: false } },
    { type: 'function', name: CHAMAR,
      description: 'Avisa a equipe que o cliente precisa de uma pessoa. Use quando o cliente pedir uma pessoa ou quando ' \
                   'você não souber resolver. Depois, diga ao cliente que alguém vai retornar, sem prometer quem nem quando.',
      parameters: { type: 'object', properties: { motivo: { type: 'string', description: 'O que o cliente precisa, em uma frase' } },
                    required: ['motivo'], additionalProperties: false } },
    { type: 'function', name: ESCREVER,
      description: 'Manda uma mensagem escrita para o cliente aqui no WhatsApp, agora, durante a ligação. Use quando o ' \
                   'cliente precisar de algo por escrito (um endereço, um valor, um passo a passo, o que vocês combinaram). ' \
                   'Escreva como você escreveria no WhatsApp, em português do Brasil, sem dizer que é IA. Depois que a ' \
                   'ferramenta confirmar, diga ao cliente o que você mandou.',
      parameters: { type: 'object', properties: { texto: { type: 'string', description: 'A mensagem, pronta para o cliente ler' } },
                    required: ['texto'], additionalProperties: false } },
    { type: 'function', name: ENCERRAR,
      description: 'Desliga a ligação. Use só depois de se despedir do cliente. O combinado fica registrado na conversa.',
      parameters: { type: 'object',
                    properties: { combinado: { type: 'string', description: 'O que ficou combinado, em uma frase (vazio se nada)' },
                                  depende_da_equipe: { type: 'boolean',
                                                       description: 'Verdadeiro quando o combinado depende de alguém da ' \
                                                                    'equipe fazer algo (mandar uma cotação, retornar, conferir)' } },
                    required: ['combinado'], additionalProperties: false } }
  ].freeze

  # `call`: a ligação (o combinado fica nela e marca o que foi mandado por escrito). nil fora de uma ligação.
  def initialize(agent:, conversation:, call: nil)
    @agent = agent
    @conversation = conversation
    @call = call
    @escritos = {}
  end

  # A Realtime não aceita `strict`: só o nome, a descrição e os parâmetros de cada uma.
  def schemas
    do_dono.values.map { |tool| tool.openai_schema.to_h.symbolize_keys.slice(:type, :name, :description, :parameters) } + DA_VOZ
  end

  def executar(nome, argumentos, call_id:)
    case nome
    when ENCERRAR then [encerrar(argumentos), :encerrar]
    when ESCREVER then [mandar_por_escrito(argumentos, call_id), nil]
    when CHAMAR then [chamar_alguem(argumentos), nil]
    when BASE then [consultar_base(argumentos), nil]
    else [do_dono_executar(nome, argumentos, call_id), nil]
    end
  end

  private

  def do_dono
    @do_dono ||= Autonomia::Agents::Tools::Bound.for_agent(@agent).index_by { |tool| tool.openai_schema.to_h.symbolize_keys[:name].to_s }
  end

  def do_dono_executar(nome, argumentos, call_id)
    tool = do_dono[nome]
    return Autonomia::Agents::Tools::Recusa.saida('unknown_tool') if tool.nil?

    tool.execute({ 'call_id' => call_id, 'arguments' => argumentos.to_s }, delivery: delivery)
  end

  # Um turno por ligação: a chave de repetição das ferramentas HTTP (Idempotency-Key) é a mesma durante a ligação.
  def delivery
    @delivery ||= Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: agent_inbox)
  end

  def agent_inbox
    Autonomia::Agents::AgentInbox.kept.find_by(agent: @agent, inbox_id: @conversation.inbox_id)
  end

  VAI_FALAR_NO_WHATSAPP = 'A equipe foi avisada. Diga que alguém da equipe vai falar com o cliente aqui no WhatsApp, sem ' \
                          'prometer quem nem quando, e sem prometer ligação.'.freeze
  SEM_REGISTRO = 'Diga com calma que não conseguiu chamar alguém agora'.freeze

  # Como no texto: com `agente_so_informa`, quem decide quem recebe é a IA de Atribuição (#2154); sem ela, a conversa
  # passa para a equipe (Voz::AvisoAEquipe). A passagem ao vivo para um colega (com a ligação em espera) vem com a
  # etapa 6 (#3512).
  def chamar_alguem(argumentos)
    motivo = ler(argumentos)['motivo'].to_s.squish.truncate(200)
    pedido = { agent: @agent, conversation: @conversation, reason: 'human_requested', motivo: motivo }
    avisou, anotou = Autonomia::Agents::Voz::AvisoAEquipe.avisar_e_anotar(**pedido)
    Rails.logger.info("[voz] chamou a equipe conv=#{@conversation.id} avisou=#{avisou} motivo_chars=#{motivo.length}")
    # "Vai retornar", ao telefone, soa como "vão te ligar": a equipe responde pela conversa, então a fala diz isso (#3530).
    return { ok: true, aviso: VAI_FALAR_NO_WHATSAPP }.to_json if avisou

    # Sem aviso, "ficou registrado" só é verdade se a nota com o pedido entrou na conversa.
    registro = anotou ? 'Diga que o pedido ficou registrado na conversa' : SEM_REGISTRO
    { ok: false, aviso: "Não deu para avisar a equipe agora. #{registro} e ofereça seguir ajudando; não prometa retorno." }.to_json
  end

  def encerrar(argumentos)
    dados = ler(argumentos)
    combinado = dados['combinado'].to_s.squish.truncate(500)
    @call&.merge_meta!(COMBINADO => combinado.presence, DA_EQUIPE => dados['depende_da_equipe'] == true)
    '{"ok":true}'
  end

  # O texto é do modelo da voz (R19: nada fixo nosso ao cliente) e sai como sai a resposta do agente de texto: em nome do
  # robô-espelho da caixa, pela janela de resposta automática do canal (a caixa WAHA não tem janela). Contra defeito, e
  # não contra uso: a mesma chamada da ferramenta (`call_id`) ou o mesmo texto na mesma ligação não sai duas vezes.
  def mandar_por_escrito(argumentos, call_id)
    texto = ler(argumentos)['texto'].to_s.strip
    return { ok: false, aviso: 'Nada foi mandado: o texto veio vazio.' }.to_json if texto.empty?
    return { ok: true, ja_mandado: true, aviso: JA_MANDADO }.to_json if ja_mandado?(texto, call_id)
    return { ok: false, aviso: SEM_JANELA }.to_json unless @conversation.can_reply_automatically?

    postar_escrito(texto)
    marcar_escrito(texto, call_id)
    { ok: true, enviado: texto }.to_json
  rescue StandardError => e
    Rails.logger.error("[voz] mandar por escrito falhou conv=#{@conversation.id} #{e.class}")
    { ok: false, aviso: NAO_SAIU }.to_json
  end

  JA_MANDADO = 'Isso já foi mandado nesta ligação. Não mande de novo.'.freeze
  SEM_JANELA = 'Não dá para mandar por escrito nesta conversa agora. Diga isso ao cliente com calma e siga pela ligação.'.freeze
  NAO_SAIU = 'A mensagem não saiu. Diga ao cliente que não conseguiu mandar agora e siga pela ligação.'.freeze

  def marcar_escrito(texto, call_id)
    @escritos[call_id.to_s] = @escritos[texto.squish.downcase] = true
    Rails.logger.info("[voz] mandou por escrito conv=#{@conversation.id} chars=#{texto.length}")
  end

  def ja_mandado?(texto, call_id)
    @escritos.key?(call_id.to_s) || @escritos.key?(texto.squish.downcase)
  end

  def postar_escrito(texto)
    robo = agent_inbox&.agent_bot_id
    raise ArgumentError, 'a agente não tem o robô-espelho nesta caixa' if robo.nil?

    Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(content: texto, message_type: 'outgoing', sender_type: 'AgentBot', sender_id: robo,
                                       private: false,
                                       content_attributes: { 'autonomia_agent_id' => @agent.id, MARCA_DO_ENVIO => @call&.id })
    ).perform
  end

  def consultar_base(argumentos)
    pergunta = ler(argumentos)['pergunta'].to_s.squish
    return { trechos: [] }.to_json if pergunta.blank?

    trechos = Autonomia::Agents::Retriever.new(agent: @agent).retrieve(pergunta, top_k: TRECHOS)
    { trechos: trechos.map { |trecho| trecho.content.to_s[0, Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS] } }.to_json
  rescue Autonomia::Agents::Retriever::RetrievalError
    { erro: 'base_indisponivel' }.to_json
  end

  def ler(argumentos)
    JSON.parse(argumentos.presence || '{}')
  rescue JSON::ParserError
    {}
  end
end
