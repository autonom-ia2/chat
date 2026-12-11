# As ferramentas da agente na ligação (#3530, contrato v1 §4): as que o dono ligou nela (Tools::Bound), no formato da
# Realtime (ou no do Responses, para o backend do GPT-Live, #3659), e quatro que só existem na voz. `executar` nunca
# levanta: a falha vira texto curto que o modelo lê e trata, como no texto. O que a ferramenta manda pelo WhatsApp sai
# na conversa pelo mesmo `delivery` do atendimento.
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
  # O rastro das consultas à base na ligação (#3630): no meta da ligação, até CONSULTAS_MAX por ligação.
  CONSULTAS = 'consultas_da_base'.freeze
  CONSULTAS_MAX = 20
  PERGUNTA_MAX = 200
  # Quanto a gravação do rastro espera o lock da ligação (o fim, a espera e a passagem gravam sob `with_lock`): passou
  # disso, o rastro fica só no log e a fala segue.
  ESPERA_DO_LOCK = '300ms'.freeze
  # #3642 PR 0: as do modelo que só leem, sem cotar nem emitir: as condições gerais na Lia e as coberturas dos planos na
  # Universal (a instrução dela manda responder o valor da cobertura por esta, nunca de memória).
  CONSULTAS_DO_MODELO = %w[consultar_condicoes_gerais coberturas_dos_planos].freeze

  DA_VOZ = [
    { type: 'function', name: BASE,
      description: 'Busca no material do negócio a resposta para uma dúvida do cliente. Use antes de dizer que não sabe.',
      parameters: { type: 'object', properties: { pergunta: { type: 'string', description: 'A dúvida, em uma frase' } },
                    required: ['pergunta'], additionalProperties: false } },
    # #3642: na prova de 11/12, depois de uma ferramenta que falhou ou demorou, o modelo chamava a equipe sem perguntar.
    { type: 'function', name: CHAMAR,
      description: 'Avisa a equipe que o cliente precisa de uma pessoa. Use quando o cliente pedir uma pessoa, ou quando ' \
                   'ele aceitar que alguém da equipe veja algo que você não conseguiu resolver: se uma ferramenta falhou ' \
                   'ou demorou, pergunte antes se ele quer, e só chame com o sim dele. Depois, diga ao cliente que alguém ' \
                   'vai retornar, sem prometer quem nem quando.',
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
    @trava = Mutex.new # na ligação, as ferramentas rodam em threads da Ponte, às vezes duas ao mesmo tempo (#3642 A1)
  end

  # A Realtime não aceita `strict`: só o nome, a descrição e os parâmetros de cada uma.
  def schemas
    do_dono.values.map { |tool| tool.openai_schema.to_h.symbolize_keys.slice(:type, :name, :description, :parameters) } + DA_VOZ
  end

  # No GPT-Live (#3659) quem chama as ferramentas é o backend, pelo Responses: as do dono vão como no texto (com
  # `strict`); as da voz, sem ele (a de encerrar tem campo opcional, que o `strict` não aceita).
  def schemas_do_apoio
    do_dono.values.map { |tool| tool.openai_schema.to_h.symbolize_keys } + DA_VOZ.map { |tool| tool.merge(strict: false) }
  end

  # Como a Ponte espera a ferramenta na ligação (#3642 A1, EsperaDaFerramenta.da); a de chamar a equipe não roda duas vezes.
  def espera(nome) = Waha::Ligacoes::Ia::EsperaDaFerramenta.da(do_dono[nome]).tap { |es| es[:escreve] ||= nome == CHAMAR }

  def executar(nome, argumentos, call_id:)
    case nome
    when ENCERRAR then [encerrar(argumentos), :encerrar]
    when ESCREVER then [@trava.synchronize { mandar_por_escrito(argumentos, call_id) }, nil]
    when CHAMAR then [chamar_alguem(argumentos), nil]
    when BASE then [consultar_base(argumentos), nil]
    else [do_dono_executar(nome, argumentos, call_id), nil]
    end
  end

  private

  def do_dono
    @do_dono ||= Autonomia::Agents::Tools::Bound.for_agent(@agent).reject { |tool| do_modelo?(tool) }
                                                .index_by { |tool| tool.openai_schema.to_h.symbolize_keys[:name].to_s }
  end

  # #3642 PR 0: as ferramentas de cotação e emissão da Lia (as do deploy) e do contratado (as do modelo) ficam fora da
  # ligação até os PRs 1 a 3, que as trazem com espera, entrega e instrução de voz; até lá a agente anota o pedido
  # (Voz::Instrucao::MANTIDA). Ficam as de consulta que a instrução do modelo manda usar antes de cotar
  # (CONSULTAS_DO_MODELO), as do dono (HTTP), a agenda e os cartões da página. Fora das listas (`schemas`,
  # `schemas_do_apoio`), o nome chamado mesmo assim cai na recusa `unknown_tool`.
  def do_modelo?(tool)
    @agent.instrucao_mantida? && tool.native? && (Array(@agent.ferramentas_da_base).map(&:to_s) - CONSULTAS_DO_MODELO).include?(tool.slug)
  end

  def do_dono_executar(nome, argumentos, call_id)
    tool = do_dono[nome]
    return Autonomia::Agents::Tools::Recusa.saida('unknown_tool') if tool.nil?

    tool.execute({ 'call_id' => call_id, 'arguments' => argumentos.to_s }, delivery: delivery)
  end

  # Um turno por ligação: a chave de repetição das ferramentas HTTP (Idempotency-Key) é a mesma durante a ligação.
  def delivery = @trava.synchronize { @delivery ||= novo_turno }

  # A chave do turno (`turno`) já sai fixada, antes de outra thread usar o turno.
  def novo_turno
    Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: agent_inbox).tap do |turno|
      turno.na_ligacao! if @call
    end.tap(&:turno)
  end

  def agent_inbox = Autonomia::Agents::AgentInbox.kept.find_by(agent: @agent, inbox_id: @conversation.inbox_id)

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

  # O trecho chega como no texto (#3630, regra do #3570): o da base do sistema (contratado e Guia) inteiro, o material do
  # cliente cortado em SNIPPET_MAX_CHARS. Cada consulta deixa rastro na ligação (`deixar_rastro`).
  def consultar_base(argumentos)
    pergunta = ler(argumentos)['pergunta'].to_s.squish
    return { trechos: [] }.to_json if pergunta.blank?

    trechos = Autonomia::Agents::Retriever.new(agent: @agent).retrieve(pergunta, top_k: TRECHOS)
    com_as_fontes(trechos)
    deixar_rastro(pergunta, trechos)
    { trechos: trechos.map { |trecho| Autonomia::Agents::PromptBuilder.conteudo_do_trecho(trecho) } }.to_json
  rescue Autonomia::Agents::Retriever::RetrievalError
    deixar_rastro(pergunta, [], indisponivel: true)
    { erro: 'base_indisponivel' }.to_json
  end

  # O rastro da consulta (#3630), para responder "a resposta estava na base e a voz não achou?": a linha de log do texto
  # (Answerer#log_retrieval), sem a pergunta, e a consulta na ligação, com a pergunta (a ligação já guarda a transcrição).
  # Falhar aqui não atrapalha a fala: o erro vai para o log e a consulta segue.
  def deixar_rastro(pergunta, trechos, indisponivel: false)
    ids = trechos.map(&:id)
    Rails.logger.info({ event: 'autonomia.agents.retrieval', feature: 'voz', agent_id: @agent.id, conversation_id: @conversation.id,
                        call_id: @call&.id, retrieved_snippet_ids: ids, base_indisponivel: indisponivel }.to_json)
    anotar_na_ligacao('pergunta' => pergunta.truncate(PERGUNTA_MAX), 'trechos' => ids, 'distancias' => distancias(trechos),
                      'indisponivel' => indisponivel, 'em' => Time.zone.now.to_i)
  rescue StandardError => e
    # Classe e causa, sem a mensagem: a do banco traz o SQL, e nele a pergunta.
    Rails.logger.error("[voz] rastro da base falhou conv=#{@conversation.id} call=#{@call&.id} erro=#{e.class} causa=#{e.cause&.class}")
  end

  # `conteudo_do_trecho` lê a fonte de cada trecho: uma consulta só para as cinco, com a ligação esperando. Sem a fonte não
  # se sabe se o trecho vai inteiro: o banco falhando aqui é a base indisponível, como no Retriever.
  def com_as_fontes(trechos)
    sem_fonte = trechos.reject { |trecho| trecho.association(:source).loaded? }
    ActiveRecord::Associations::Preloader.new(records: sem_fonte, associations: :source).call if sem_fonte.any?
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[voz] fontes da base falharam conv=#{@conversation.id} #{e.class}")
    raise Autonomia::Agents::Retriever::RetrievalError, 'retrieval_unavailable'
  end

  # nil no trecho sem distância medida. O que veio do reforço por palavra (Retriever#merge_lexical) traz o patamar fixo
  # de acerto forte (RETRIEVAL_STRONG_MATCH), não uma distância medida.
  def distancias(trechos)
    trechos.map { |trecho| trecho.try(:neighbor_distance)&.to_f&.round(4) }
  end

  # Acrescenta no banco, sem ler o meta: só a chave das consultas muda, e o que outro processo grava na ligação ao mesmo
  # tempo (o combinado, a espera, a passagem) fica. Passando de CONSULTAS_MAX, as novas ficam só no log.
  def anotar_na_ligacao(consulta)
    return if @call.nil?

    lista = "COALESCE(meta -> '#{CONSULTAS}', '[]'::jsonb)"
    novo = "jsonb_set(COALESCE(meta, '{}'::jsonb), '{#{CONSULTAS}}', #{lista} || jsonb_build_array(?::jsonb))"
    escopo = @call.class.where(id: @call.id).where("jsonb_array_length(#{lista}) < ?", CONSULTAS_MAX)
    @call.class.transaction do
      @call.class.connection.execute("SET LOCAL lock_timeout = '#{ESPERA_DO_LOCK}'")
      escopo.update_all(["meta = #{novo}", consulta.to_json]) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def ler(argumentos)
    JSON.parse(argumentos.presence || '{}')
  rescue JSON::ParserError
    {}
  end
end
