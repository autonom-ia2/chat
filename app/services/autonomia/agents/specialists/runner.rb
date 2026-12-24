# Roda UM turno do especialista (#311) e devolve TEXTO para o agente principal.
#
# O principal chama `consultar_<slug>` com um pedido em português. Aqui o especialista roda seu
# próprio ciclo — instrução própria, ferramentas próprias — e responde em texto. O principal
# nunca vê estrutura nem as ferramentas do especialista.
#
# O DE COTAÇÃO DEVOLVE FATOS, NÃO PROSA (item 9 da auditoria de voz, 26/09/2026): o que fez, o que entrou, o que não
# coube, o que falta e o que a pessoa revelou, rotulados (`Insurance::QuoteAgent::RetornoDoEspecialista`), e a fala é
# da Lia. O principal continua recebendo texto; os especialistas de fora da cotação seguem com a prosa.
#
# NUNCA LEVANTA. Qualquer falha vira uma frase curta que volta ao principal como saída da
# função, do mesmo jeito que `Autonomia::Agents::Tools::HttpExecutor` faz: o turno segue e o cliente recebe
# resposta, em vez de silêncio. A mensagem nunca carrega o prompt nem detalhe de credencial.
class Autonomia::Agents::Specialists::Runner
  # O especialista de fora da cotação responde em prosa, com formato garantido — assim ele não devolve JSON cru ao
  # principal nem inventa um formato diferente a cada turno. O de cotação usa `RetornoDoEspecialista::SCHEMA`.
  RESULT_SCHEMA = {
    name: 'autonomia_specialist_result',
    schema: {
      type: 'object',
      properties: {
        # O que o principal lê. Texto corrido, em português.
        resposta: { type: 'string' },
        # O que ainda falta para concluir. O principal usa isto para saber o que perguntar ao
        # cliente — sem ter que conhecer os campos do ramo.
        dados_faltando: { type: 'array', items: { type: 'string' } }
      },
      required: %w[resposta dados_faltando],
      additionalProperties: false
    }
  }.freeze

  MAX_REQUEST_CHARS = 6_000
  MAX_OUTPUT_CHARS = 6_000
  MAX_TOOL_OUTPUT_CHARS = 8_000
  # RODADAS DE FERRAMENTA POR TURNO (#585). Com uma só — o padrão do cliente —, a recusa da conferência
  # chegava na ida de FECHAMENTO, já sem ferramenta: o especialista sabia a troca e não podia chamar de
  # novo, e em 21/09/2026 isso virou "vou seguir" sem cotação. Seis, por decisão do Rodrigo no mesmo dia,
  # e SEM o relógio cortar nenhuma: o orçamento cobre cada rodada no teto de uma chamada. O que limita é a
  # rodada. Seis rodadas não viram seis cotações do mesmo bem: o `Bound` abre uma execução por bem em cada turno
  # (a faixa, chat#615), e o mesmo pedido com outro nome também é recusado. Bens diferentes cotam em paralelo, de
  # propósito. Roda no ReplyJob, fora de requisição web.
  RODADAS_DE_FERRAMENTA = 6
  SEGUNDOS_POR_CHAMADA = Crm::Ai::ResponsesClient::REQUEST_TIMEOUT
  SEGUNDOS_DE_FERRAMENTA = RODADAS_DE_FERRAMENTA * SEGUNDOS_POR_CHAMADA
  FEATURE = 'agente_especialista'.freeze
  INDISPONIVEL = 'Especialista indisponível no momento.'.freeze

  # A SITUAÇÃO DA COTAÇÃO, DITA PELO SISTEMA (#585). O principal só conhece a prosa do especialista, e
  # em 21/09/2026 (conversa display 73) a conferência recusou a cotação e a Lia disse ao cliente "Vou
  # seguir com assistência completa…" sem nada aberto. Se a cotação abriu quem sabe é o `Delivery`,
  # não o modelo: quando o especialista tentou uma ferramenta assíncrona, o resultado sai com uma destas
  # frases no fim. É para o principal, não para o cliente — ele continua escrevendo com as palavras dele.
  COTACAO_ABERTA = 'SITUAÇÃO DA COTAÇÃO, dita pelo sistema: a cotação foi aberta nesta consulta.'.freeze
  COTACAO_NAO_ABERTA = 'SITUAÇÃO DA COTAÇÃO, dita pelo sistema: nenhuma cotação foi aberta nesta consulta. ' \
                       'Não diga ao cliente que vai cotar, que está cuidando da cotação nem que vai seguir com ela. ' \
                       'Diga o que falta, faça a pergunta, ou conte que ainda não foi possível cotar.'.freeze
  COTACAO_EXISTENTE = 'SITUAÇÃO DA COTAÇÃO, dita pelo sistema: nenhuma cotação nova foi aberta nesta consulta porque ' \
                      'esta conversa já tem uma, em andamento ou concluída. Fale dela; não diga que abriu outra.'.freeze

  # `history` e `documents` são o que o PRINCIPAL recebeu neste turno (entrega 1): a conversa
  # pública e os PDFs anexados agora. O especialista os lê ANTES do bilhete — é o que faz o CPF que
  # o cliente escreveu chegar ao formulário mesmo quando o principal não o repetiu no pedido, e a
  # apólice em PDF alimentar a renovação sem ninguém digitar.
  # `prazo` (tema 14): só o ajudante recebe, com o que resta da resposta do principal (no máximo 5 min).
  # `so_consulta` (#4165): numa sugestão para a equipe, ele trabalha sem as ferramentas que gravam fora ou cobram.
  def initialize(specialist:, request:, delivery: nil, history: [], documents: [], prazo: nil, so_consulta: false) # rubocop:disable Metrics/ParameterLists
    @specialist = specialist
    @so_consulta = so_consulta
    @request = request.to_s.strip
    # CONTEXTO DE ENTREGA (#313), repassado do principal. É por aqui que a ferramenta ASSÍNCRONA
    # funciona no caminho que importa: o `Answerer` REMOVE do principal todo slug reservado por um
    # especialista habilitado, então a cotação só é alcançável a partir daqui.
    @delivery = delivery
    @history = history
    @documents = documents
    # Tema 14: o vínculo com um ajudante muda o ciclo (`LacoDoAjudante`); a Cotação fica com nil e as constantes dela.
    @laco_do_ajudante = if specialist.delegado?
                          ::Autonomia::Agents::Specialists::LacoDoAjudante.new(vinculo: specialist, delivery: delivery, prazo: prazo)
                        end
  end

  # -> String (sempre). Nunca nil, nunca exceção.
  #
  # CADA SAÍDA EM QUE O ESPECIALISTA NÃO TRABALHA É REGISTRADA (entrega 6). A cotação só é
  # alcançável por aqui; quando o especialista não roda, o pedido de cotar morreu antes da
  # ferramenta — e até 10/09/2026 uma credencial em branco deixava ZERO rastro.
  def call
    return recusar('especialista_sem_pedido', 'O especialista não recebeu um pedido.') if @request.blank?

    credential = Crm::Ai::CredentialResolver.new(account: @specialist.account).resolve
    return recusar('especialista_sem_credencial', INDISPONIVEL) if credential.blank?

    parsed = generate(credential)
    avisar_rodadas_esgotadas
    com_situacao(parsed.nil? ? recusar('especialista_sem_resposta', INDISPONIVEL) : format_result(parsed))
  rescue StandardError => e
    # NUNCA ecoar e.message: pode conter o prompt ou a requisição assinada.
    Rails.logger.warn("[autonomia][specialist] failed specialist=#{@specialist.id} #{e.class}")
    com_situacao(recusar('especialista_falhou', INDISPONIVEL))
  end

  # Tema 14 (#1434): por que o especialista não trabalhou (o código da recusa), e quantas rodadas de ferramenta ele usou.
  # O `Specialists::Ajudante` lê os dois para registrar `consulted` ou `consult_failed`; a Cotação não os usa.
  attr_reader :motivo

  def rodadas_usadas = @rodadas_usadas.to_i

  # A busca na base do ajudante falhou por um erro esperado (banco ou embedding): ele trabalhou sem a base.
  def base_falhou?
    @laco_do_ajudante.present? && @laco_do_ajudante.base_falhou?
  end

  private

  def generate(credential)
    @abertas_antes = @delivery&.runs&.size.to_i
    ajustes = ajustes_do_laco
    raw = Crm::Ai::ResponsesClient.new(
      credential: credential, feature: ajustes[:feature], account: @specialist.account
    ).create_with_tool_executor(
      model: Autonomia::Agents::Config::ANSWERER_MODEL,
      instructions: @specialist.effective_instruction,
      input: entrada,
      schema: fatos? ? ::Autonomia::Insurance::QuoteAgent::RetornoDoEspecialista::SCHEMA : RESULT_SCHEMA,
      reasoning_effort: Autonomia::Agents::Config::ANSWERER_REASONING_EFFORT,
      tools: tool_schemas,
      timeout: ajustes[:timeout],
      max_rodadas: RODADAS_DE_FERRAMENTA,
      max_segundos: ajustes[:max_segundos]
    ) { |calls| execute_tool_calls(calls) }
    parsed = JSON.parse(raw[:text])
    parsed.is_a?(Hash) ? parsed : nil
  rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError
    nil
  end

  # A conversa e os documentos primeiro, o bilhete por último. É a POSIÇÃO no prompt, não uma
  # autorização: o que o especialista pode fazer é o catálogo dele que decide (`specialist_tools`),
  # e o modelo é quem decide se faz — a conversa e os anexos entram como dado, cercados.
  def entrada
    materia = Autonomia::Agents::Specialists::Materia.new(delivery: @delivery, history: @history,
                                                          documents: @documents, agent: @specialist.agent,
                                                          faixa: ::Autonomia::Insurance::QuoteAgent::Builder.ramo_do_especialista(@specialist))
    pedido = "PEDIDO DO ATENDENTE:\n#{Autonomia::Agents::Config.truncate_text(@request, MAX_REQUEST_CHARS)}"
    aviso = Autonomia::Agents::Tools::SoConsulta.aviso(@specialist.tools, @so_consulta)
    [*materia.mensagens, *@laco_do_ajudante&.base(@request), *aviso, Autonomia::Agents::PromptParts::Mensagem.montar('user', pedido)]
  end

  # A etiqueta de consumo e os relógios do laço: os da Cotação, ou os do ajudante (tema 14).
  def ajustes_do_laco
    @laco_do_ajudante&.ajustes || { feature: FEATURE, timeout: SEGUNDOS_POR_CHAMADA, max_segundos: SEGUNDOS_DE_FERRAMENTA }
  end

  def tool_schemas
    specialist_tools.map(&:openai_schema).presence
  end

  def specialist_tools
    @specialist_tools ||= Autonomia::Agents::Tools::SoConsulta.entre(@specialist.tools, @so_consulta)
  end

  # Mesmo contrato do Answerer: cada chamada vira um `function_call_output`. Ferramenta
  # desconhecida não derruba o turno — devolve erro nomeado e o modelo decide o que fazer.
  # Cada chamada desta rodada devolve [a saída ao modelo, a recusa da ferramenta assíncrona ou nil]; as recusas vão à
  # contagem das rodadas (`#rodadas`).
  def execute_tool_calls(calls)
    by_slug = specialist_tools.index_by(&:slug)
    # #1430 (desenho D): as consultas HTTP em segundo plano da rodada saem todas antes de esperar (`Bound#disparar`), numa
    # janela que é desta rodada.
    ::Autonomia::Agents::Tools::ConsultaNoTurno.nova_rodada(@delivery) if @delivery
    Array(calls).each { |call| by_slug[call['name'].to_s]&.disparar(call, turno: @delivery) }
    @rodadas_usadas = rodadas_usadas + 1
    resultados = Array(calls).map { |call| executar(by_slug[call['name'].to_s], call) }
    rodadas.rodada!(resultados.filter_map(&:last))
    resultados.map(&:first)
  end

  def executar(tool, call)
    assincrona = tool&.async?
    @tentou_cotar = true if assincrona && @laco_do_ajudante.nil?
    abertas = execucoes_do_turno
    output = saida_da_ferramenta(tool, call)
    recusa = output if assincrona && execucoes_do_turno == abertas
    [{ type: 'function_call_output', call_id: call['call_id'], output: output.to_s.truncate(MAX_TOOL_OUTPUT_CHARS) }, recusa]
  end

  def saida_da_ferramenta(tool, call)
    return sem_ferramenta(call) if tool.blank?
    return @laco_do_ajudante.executar(tool, call) if @laco_do_ajudante

    tool.execute(call, delivery: @delivery)
  end

  # AS SEIS RODADAS ESGOTADAS SEM COTAÇÃO VIRAM NOTA À EQUIPE NA HORA (chat#718). Quem decide é
  # `Insurance::RodadasEsgotadas`, que não faz nada fora do especialista de cotação: os outros especialistas não mudam.
  def rodadas
    @rodadas ||= ::Autonomia::Insurance::RodadasEsgotadas.new(
      specialist: @specialist, delivery: @delivery, rodadas: RODADAS_DE_FERRAMENTA
    )
  end

  def execucoes_do_turno
    @delivery&.runs.to_a.size
  end

  def avisar_rodadas_esgotadas
    abriu = execucoes_do_turno > @abertas_antes.to_i || @delivery.try(:cotacao_existente?)
    rodadas.avisar!(tentou_cotar: @tentou_cotar, abriu: abriu)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][specialist] aviso de rodadas falhou specialist=#{@specialist.id} #{e.class}")
  end

  # Ferramenta que o especialista não tem: recusa nomeada E REGISTRADA (entrega 6). Foi exatamente
  # assim que a Lia ficou muda em 08/09/2026 — especialista nascido sem `cotar_seguro` —, e nada
  # dizia isso em lugar nenhum.
  # Chamada pela constante, sem apelido local: a varredura reconhece a saída pelo receptor `Recusa`.
  def sem_ferramenta(call)
    Autonomia::Agents::Tools::Recusa.para_modelo(
      'tool_not_available', slug: Autonomia::Agents::Tools::Recusa.slug_conhecido(call['name'], @specialist.agent),
                            delivery: @delivery, agente: @specialist.agent
    )
  end

  # Recusa em PROSA ao principal, registrada com a conversa (o `delivery` desce do principal) e o
  # agente dono do especialista. O texto que o principal lê não muda.
  def recusar(codigo, texto)
    @motivo = codigo
    Autonomia::Agents::Tools::Recusa.registrar(codigo, slug: @specialist.function_name, agente: @specialist.agent,
                                                       conversa: Autonomia::Agents::Tools::Recusa.conversa_de(@delivery))
    texto
  end

  # O texto que vai ao principal, com a situação da cotação no fim quando o especialista tentou uma
  # ferramenta assíncrona. Sem tentativa (uma dúvida respondida), nada é acrescentado.
  def com_situacao(texto)
    return texto unless @tentou_cotar

    [texto, situacao].join(' ')
  end

  def situacao
    novas = @delivery&.runs.to_a.drop(@abertas_antes.to_i)
    return cotacao_aberta(novas) if novas.any?
    return COTACAO_EXISTENTE if @delivery.try(:cotacao_existente?)

    COTACAO_NAO_ABERTA
  end

  # OS BENS QUE ABRIRAM (revisão da chat#615): com dois carros pedidos e um barrado por falta de dado, "a cotação foi
  # aberta" fazia a Lia prometer os dois. A lista diz quais abriram; o bem que não está nela não foi cotado.
  def cotacao_aberta(novas)
    faixa = ::Autonomia::Insurance::Faixa
    bens = novas.map { |run| faixa.descricao(run) }.join('; ')
    nome = (faixa::NOME_NA_CONVERSA if novas.any? { |run| faixa.item(run) })
    ["#{COTACAO_ABERTA} Bens com cotação aberta: #{bens}.", nome,
     'Bem pedido que não está nesta lista não foi cotado: não diga ao cliente que ele está sendo cotado.'].compact.join(' ')
  end

  # O ESPECIALISTA DE COTAÇÃO DEVOLVE FATOS, e a fala é da Lia (item 9 da auditoria de voz, 26/09/2026): o contrato
  # mora em `Insurance::QuoteAgent::RetornoDoEspecialista`. Os outros especialistas seguem com a prosa.
  def fatos?
    return @fatos if defined?(@fatos)

    @fatos = ::Autonomia::Insurance::QuoteAgent::RetornoDoEspecialista.aplica?(@specialist)
  end

  # O principal recebe texto, não estrutura: os fatos rotulados, ou a resposta com as pendências.
  def format_result(parsed)
    texto = fatos? ? ::Autonomia::Insurance::QuoteAgent::RetornoDoEspecialista.texto(parsed) : prosa(parsed)
    return recusar('especialista_nao_concluiu', 'O especialista não conseguiu concluir.') if texto.blank?

    Autonomia::Agents::Config.truncate_text(texto, MAX_OUTPUT_CHARS)
  end

  def prosa(parsed)
    resposta = parsed['resposta'].to_s.strip
    faltando = Array(parsed['dados_faltando']).map { |item| item.to_s.strip }.reject(&:blank?)
    parts = [resposta.presence]
    parts << "Ainda falta: #{faltando.join(', ')}." if faltando.any?
    parts.compact.join(' ').presence
  end
end
