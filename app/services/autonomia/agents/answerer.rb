module Autonomia
  module Agents
    # Motor de resposta SÍNCRONO (modo Testar): Retriever -> PromptBuilder -> ResponsesClient#create
    # -> parse -> PORTÃO DE CONFIANÇA. O AGENTE decide o handoff (via instruction/handoff_rule,
    # capturado em should_handoff/handoff_reason); o Answerer apenas CAPTURA essa decisão + a
    # confiança e aplica o portão. NÃO executa reassignment (Fase D). Em sandbox não há conversa real.
    #
    # SEGURANÇA: o prompt montado (scaffold + instruction) vai direto ao ResponsesClient via
    # `instructions` e é descartado. NUNCA entra no AnswerResult nem em log.
    class Answerer
      include InsistirNaVolta

      # Recusa "não tenho/não encontrei informação" (pt/en). Determinístico, p/ rebaixar confiança (P2.1).
      # NÃO casa recusa de injeção/fora-de-escopo (texto próprio) nem negação factual firme ("não, a X não faz").
      NO_INFO_PATTERNS = [
        /n[ãa]o\s+(?:tenho|possuo|encontr|localiz|disponho)/i,
        /(?:sem|n[ãa]o\s+h[áa])\s+informa[çc]/i,
        /informa[çc][ãa]o\s+(?:suficiente|dispon[íi]vel)/i,
        /(?:don'?t|do not)\s+have\s+(?:enough\s+)?info/i,
        /(?:no|not enough)\s+information/i
      ].freeze

      # Frases que AFIRMAM uma fonte de conhecimento ("nosso material/catálogo/base"). Removidas quando não
      # houve fonte real nem âncora na instrução (P2.2b) — evita citar material inexistente (S08).
      GROUNDING_PHRASE_PATTERNS = [
        /\bcom\s+base\s+(?:no|nos|na|nas)\s+(?:nosso|nossa|nossos|nossas)\s+[\wà-ú]+(?:\s+de\s+atendimento)?[,.:]?\s*/i,
        /\b(?:no|em)\s+(?:nosso|nossa)\s+(?:material|cat[áa]logo|base|sistema)[,.:]?\s*/i,
        /\baccording\s+to\s+our\s+[\w]+[,.:]?\s*/i
      ].freeze

      # Especificidade fabricável numa reply (preço, horário, passo numerado, SKU). Aciona o gate NOKB (P2.2a).
      SPECIFICS_PATTERNS = [
        /R\$\s?\d/,                              # preço
        /\b\d{1,2}\s?[:h]\d{2}\b/,               # horário
        /\b(?:passo|etapa|step)\s*\d/i,          # passo numerado
        /^\s*\d+[.)]\s+\S/,                      # lista numerada (início de linha)
        /\b[A-Z]{2,}-\d{2,}\b/                   # SKU/código tipo ST-045
      ].freeze

      GENERIC_HANDOFF_REASONS = %w[
        low_confidence other outro not_specified nao_especificado other_not_specified outro_nao_especificado
      ].freeze
      EXPLICIT_HANDOFF_REASONS = %w[
        human_requested action_required needs_human customer_requested_human
      ].freeze

      # Cinto determinístico do desbloqueio de conhecimento geral (fix Schengen C, 2026-07-04 — Codex
      # HIGH #118): o ramo !claims_knowledge do portão confia no auto-rótulo do modelo. Se ele rotular
      # ERRADO um fato do NEGÓCIO como "geral" (answered_from_knowledge=false, confiança alta, sem
      # snippet), a alucinação passaria. Reply NÃO-ancorada que afirma fato do PRÓPRIO negócio em
      # primeira pessoa ("nosso plano/nossa apólice…", "cobrimos/oferecemos/garantimos", "custa R$")
      # é rebaixada p/ < threshold → handoff. Fato geral do MUNDO ("o Tratado de Schengen exige…")
      # não casa (sem 1ª pessoa do negócio) e segue passando. Recusa de injeção não casa (curta,
      # neutra, sem afirmação de negócio) → invariante P1 preservada.
      UNGROUNDED_BUSINESS_CLAIM_PATTERNS = [
        /\bnoss[oa]s?\s+(?:plano|ap[óo]lice|cobertura|contrato|empresa|pol[íi]tica|pre[çc]o|valor|taxa|prazo)/i,
        /\b(?:cobrimos|oferecemos|garantimos|reembolsamos|entregamos)\b/i,
        # Entidade do negócio como SUJEITO + verbo assertivo ("O plano cobre X", "A apólice garante Y",
        # "Este seguro inclui Z") — 2ª rodada Codex: a forma natural sem 1ª pessoa também é claim.
        /\b(?:o|a|este|esta|seu|sua)\s+(?:plano|ap[óo]lice|cobertura|contrato|seguro|franquia)\b[^.!?\n]{0,40}
         \b(?:cobre|inclui|garante|autoriza|reembolsa|custa|vence|oferece|permite|d[áa]\s+direito|[ée]\s+de)\b/xi,
        # "O prazo/reembolso/valor ... é/são/leva/custa/vale/acontece/ocorre/em até ..." — número operacional.
        /\b(?:o|a)?\s?(?:prazo|reembolso|pre[çc]o|valor|taxa|car[êe]ncia|franquia|an[áa]lise)\b[^.!?\n]{0,40}
         \b(?:[ée]|s[ãa]o|leva|custa|vale|acontece|ocorre|[ée]\s+feit[oa]|em\s+at[ée])\b/xi,
        # Voz passiva/existencial (3ª rodada Codex): "está coberto/incluído", "há/existe cobertura",
        # "plano contratado cobre" — claim de negócio sem sujeito explícito.
        /\best[áa]\s+(?:cobert[oa]|inclu[íi]d[oa])\b/i,
        /\b(?:h[áa]|existe)\s+cobertura\b/i,
        /\bplano\s+contratado\b/i,
        /\bem\s+at[ée]\s+\d+\s+(?:dias?|horas?|meses)\b/i,
        /\bcusta\s+R?\$?\s?\d/i
      ].freeze

      # O que vem antes da mensagem que a pessoa mandou no meio do trabalho do Guia (`mensagens_novas_da_pessoa`).
      AVISO_DE_MENSAGEM_NOVA = 'A pessoa mandou a mensagem a seguir enquanto você trabalhava no pedido dela. ' \
                               'Leia junto com o que ela já tinha pedido e decida o que fazer a partir daqui.'.freeze
      # A prova do ajuste: o teto de cada resposta (entrega B do #1428).
      PROVA_TIMEOUT_S = 30
      # Na prova o agente roda sem ferramenta: ele é avisado para não afirmar o que não fez.
      AVISO_DA_PROVA = 'Isto é um teste sem ferramentas: não diga que agendou, enviou ou registrou algo; diga o que faria.'.freeze

      def initialize(agent:, query:, history: [], images: [], documents: [], allow_web_search: true,
                     trust_instruction: false, audience: :customer, retrieval_query: nil, delivery: nil,
                     operador: nil, max_rodadas: 1, max_segundos: nil, feature: 'agente_resposta',
                     fixos: [], contexto_do_turno: nil, memoria: nil, prova: false, formato: FormatoDoComentario::CONVERSA,
                     care_id: nil, uma_escrita_por_turno: false, esforco: Config::ANSWERER_REASONING_EFFORT, so_consulta: false, no_limite: nil)
        @agent = agent
        # #2918: nas rodadas das prontas e do contratado cujo modelo diz rodadas (`Contratados.rodadas`, #3273), a
        # ferramenta que escreve roda uma vez por turno (`RodadasDoTurno`).
        @uma_escrita = Tools::UmaEscritaPorTurno.new(agente: agent, delivery: delivery) if uma_escrita_por_turno
        # #1428 (parte 3, entrega B): a PROVA DO AJUSTE. Nenhuma ferramenta vai ao modelo (nem a busca na web, nem
        # especialista ou ajudante): sem `tools`, o ResponsesClient faz uma chamada só e nada pode ser executado. Teto
        # curto e sem nova tentativa: roda num job, e a tela espera.
        @prova = prova
        # Os blocos de memória do turno (#1601/#1755), repassados ao PromptBuilder. nil: nada muda.
        @memoria = memoria
        # Regra do sistema para ESTE turno, repassada ao PromptBuilder (#1669: a equipe escreveu na conversa). nil:
        # nada muda.
        # #2458: a resposta a um comentário de post (FormatoDoComentario; formato desconhecido é ArgumentError). Na
        # conversa (padrão), nada muda; no comentário, a regra do formato vai junto da regra do turno e nenhuma
        # ferramenta vai ao modelo.
        # #2487: e o cuidado do comentário (`care_id`), para a busca ler também o material só daquele post ou anúncio.
        # #4165: e se é uma sugestão para a equipe, em que o agente só consulta (`Tools::SoConsulta`).
        # #4082: e o esforço do raciocínio, que no Guia é outro (`Guide::Chat::ESFORCO`).
        guardar_o_turno(formato, contexto_do_turno, care_id, so_consulta, esforco)
        @query = query.to_s
        # Quando a query composta embute contexto ANTES da pergunta real (ex.: copiloto chat com
        # transcrição), o truncamento do Retriever (que preserva o começo) cortaria a pergunta fora
        # do embedding. O caller passa aqui só a pergunta, usada exclusivamente no retrieval.
        # Sem override, a busca procura com a mensagem e com ela reescrita com o assunto da conversa (#3590, uma lista); a
        # pergunta ao modelo não muda.
        @retrieval_query = retrieval_query.presence || RetrievalQuery.new(agent: agent, query: @query, history: history).call
        # Trechos que entram sempre, antes dos que a busca achar (o Guia: os fluxos da tela em que a
        # pessoa está). Vazio para os demais agentes: nada muda para eles.
        @fixos = Array(fixos)
        @history = history
        @images = Array(images)
        # Texto dos PDFs que o cliente anexou NESTE turno (#319). Na renovação é a apólice.
        @documents = Array(documents)
        # AUDIÊNCIA (Onda 1 v2): :customer (operate/cliente) | :attendant (copiloto) | :system (Guia).
        # A superfície decide; repassado ao PromptBuilder (que força :system p/ agente com system_key).
        @audience = audience
        # Guia da Plataforma desliga o web search: deve responder SÓ da base (KB), nunca de fonte
        # externa. Default true preserva o comportamento dos demais agentes.
        @allow_web_search = allow_web_search
        # MODO INSTRUÇÃO-DIRIGIDO (operate/atendimento ao cliente): devolve a resposta do modelo COMO
        # VEIO, sem portão de confiança / handoff de sistema / sanitização / anti-improviso — a
        # INSTRUÇÃO manda (decisão do PO). Default false preserva o Guia e o copiloto, que mantêm o portão.
        @trust_instruction = trust_instruction
        # CONTEXTO DE ENTREGA (#313): presente só no atendimento (Operate). É o que permite uma
        # ferramenta ASSÍNCRONA ser aceita — sem ele a ferramenta continua no catálogo (o Testar
        # precisa mostrar o mesmo agente da produção) mas recusa o disparo com erro nomeado.
        @delivery = delivery
        # QUEM está pedindo (#568). Só o Guia usa: as ferramentas dele leem e
        # mudam a conta com a permissão da pessoa logada, não com a do agente.
        @operador = operador
        # Quantas idas ao modelo PODEM usar ferramenta. Uma — o padrão — é o
        # comportamento de sempre: chama, executa, e a resposta final vem sem
        # ferramenta. O Guia pede mais porque precisa olhar o que voltou e ler de
        # novo (outra página, outros campos, outro recurso). O default fica em 1
        # de propósito: subir isso para o Agente de Cotação, cujas ferramentas
        # são caras e assíncronas, é decisão que exige medição própria.
        # `no_limite`: o que o modelo lê se as rodadas ou o tempo acabarem antes do trabalho (#4082).
        @laco = { max_rodadas: max_rodadas, max_segundos: max_segundos, no_limite: no_limite }.compact
        # A etiqueta do custo na Gestão IA (#861). O Guia passa 'guia': com a do atendimento, o gasto
        # dele sumia dentro de "Assistente de respostas".
        @feature = feature
      end

      # -> Autonomia::Agents::AnswerResult
      # O estado da agenda é lido uma vez no turno (gate das ferramentas e instrução, #1307).
      def answer
        ::Autonomia::Agents::Tools::Native::Agenda.no_turno { answer_no_turno }
      end

      def answer_no_turno
        @conferencia_da_fala = conferencia_da_fala
        # #1479: opções e botão de link na resposta ao cliente. Desligado, o pedido ao modelo fica o de antes.
        @interacao = @trust_instruction && Interacao.disponivel?(agent: @agent, delivery: @delivery, audience: @audience)
        # #1479 F2: e o pedido de localização, com a flag da conta.
        @localizacao = @interacao && Interacao::PedidoDeLocalizacao.no_turno?(@delivery.conversation)
        # Tema 14: o relógio do prazo da resposta começa aqui, e não na primeira consulta ao ajudante.
        @orcamento_dos_ajudantes = Ajudantes::Orcamento.new
        snippets = retrieve_snippets
        parsed = generate(snippets)
        log_retrieval(snippets, parsed)
        return trust_instruction_result(conferir_fala(parsed), snippets) if @trust_instruction
        return safe_handoff(@motivo_da_falha || 'ai_unavailable') if parsed.nil?

        ::Autonomia::Guide::BotoesDaResposta.new(parsed, agente: @agent, operador: @operador).montar if @operador
        build_result(parsed, snippets)
      rescue Autonomia::Agents::Retriever::RetrievalError
        # #14 — falha de INFRA no retrieval (banco/pgvector). Só chega aqui no fluxo GATEADO
        # (Guia/copiloto): retrieve_snippets só re-levanta quando NÃO é trust_instruction. Handoff
        # seguro com motivo distinto (não "sem KB" nem resposta ungrounded). Operate degrada p/ [].
        safe_handoff('retrieval_unavailable')
      end

      # Operate: a resposta do modelo passa direto (a instrução decide tudo, inclusive escalar e o sinal
      # de silêncio `conversation_closed_for_now`). NUNCA aplica portão/handoff de sistema. Falha de IA
      # (parsed nil) -> reply nil -> o Responder fica em SILÊNCIO (sem fallback de sistema).
      # `handoff` só REPASSA o sinal da instrução (should_handoff) — não altera a resposta; o Responder
      # o usa para fechar o ciclo do ai_assignee (#284).
      def trust_instruction_result(parsed, snippets)
        return AnswerResult.new(reply: nil, confidence: 0.0, handoff: { should: false, reason: nil },
                                used_knowledge: [], answered_from_knowledge: false, raw_reply: nil,
                                error: 'ai_unavailable') if parsed.nil?

        AnswerResult.new(
          reply: conferir_precos(parsed['reply']), confidence: clamp(parsed['confidence'].to_f),
          handoff: { should: parsed['should_handoff'] == true, reason: parsed['handoff_reason'].presence },
          used_knowledge: used_knowledge(parsed['used_snippet_ids'], snippets, parsed),
          answered_from_knowledge: parsed['answered_from_knowledge'] == true,
          raw_reply: parsed['reply'], interacao: interacao_do_turno(parsed, snippets)
        )
      end

      private

      # O formato da resposta, a regra do turno e o cuidado do comentário, conferidos juntos (FormatoDoComentario).
      def guardar_o_turno(formato, contexto_do_turno, care_id, so_consulta, esforco)
        @so_consulta = so_consulta
        @esforco = esforco
        @formato = FormatoDoComentario.conferido(formato)
        @contexto_do_turno = FormatoDoComentario.contexto_do_turno(contexto_do_turno, @formato)
        @care_id = FormatoDoComentario.cuidado_conferido(care_id, @formato)
      end

      # #1479: a interação pedida pelo modelo; o endereço do link precisa ser um dos que o dono autorizou
      # (`Interacao::Enderecos.do_dono`): a instrução e a base, e a saída de ferramenta dentro de um endereço delas. O
      # link recusado vai à telemetria do turno (sem o endereço) e a resposta segue sem ele. Os endereços do dono só são
      # lidos quando o modelo pediu um link.
      def interacao_do_turno(parsed, snippets)
        return unless @interacao

        pedido = parsed['interacao']
        return Interacao.do_modelo(pedido, enderecos: Set.new, localizacao: @localizacao) unless pedido.is_a?(Hash) && pedido['tipo'] == 'link'

        enderecos = Interacao::Enderecos.do_dono(dono: [@prompt.instructions, *snippets.map { |trecho| trecho.content.to_s }],
                                                 ferramentas: @saidas_do_turno.to_a)
        Interacao.do_modelo(pedido, enderecos: enderecos).tap { |interacao| link_recusado if interacao.nil? }
      end

      def link_recusado
        ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:link_recusado, conversation_id: @delivery.conversation.id, agent: @agent.id)
      end

      # A FALA COM PREÇO SAI CONFERIDA (fatia 3 do #420). Quando `ver_resultado_da_cotacao` rodou neste turno, a
      # resposta passa por `ConferenciaDePrecos`, que pode pedir ao modelo uma reescrita (`reescrever`).
      #
      # SEM LEITURA NO TURNO TAMBÉM (revisão adversarial de 24/09/2026): a fala com valor em reais que ninguém leu
      # neste turno era publicada sem conferência. Agora a referência é o resultado guardado, o mesmo que a
      # ferramenta leria (`referencia_guardada`), e só o valor posto numa seguradora é conferido (`so_atribuidos`):
      # o valor solto (danos materiais, valor a segurar, franquia pedida) não é preço de ninguém. Fala sem valor segue
      # como estava.
      def conferir_precos(reply)
        return reply if @delivery.nil? || reply.blank?

        lido = @delivery.resultado_do_turno
        dados = lido || referencia_guardada(reply)
        return reply if dados.nil?

        ConferenciaDePrecos.new(dados, conversa: @delivery.conversation&.id, so_atribuidos: lido.nil?).publicavel(reply) do |pedido|
          reescrever(reply, pedido)
        end
      end

      # Só no Agente de Cotação, e só quando a fala escreve valor: a conferência sem valor nenhum não tem o que
      # barrar. -> `ConferenciaDePrecos::Dados` da cotação do evento, ou das cotações com preço da conversa, ou nil.
      def referencia_guardada(reply)
        return nil unless @agent.agent_type == 'insurance_quote'
        return nil if ConferenciaDePrecos.valores(reply).empty?

        Tools::Native::InsuranceQuoteResult.referencia_guardada(
          @delivery.conversation&.id, agent: @agent, execucao: @delivery.execucao_do_evento
        )
      rescue StandardError => e
        # Falha ao ler a referência não derruba o turno (revisão da frente 4): a fala sai como saía antes, sem esta
        # conferência, e a cotação aceita no turno não é descartada. O log leva só a classe do erro.
        Rails.logger.warn("[autonomia][conferencia] referencia guardada indisponivel conversa=#{@delivery.conversation&.id} #{e.class}")
        nil
      end

      # A reescrita pedida pela conferência: a mesma instrução e a mesma conversa do turno, a fala que não
      # bateu e o pedido, sem ferramenta. -> o Hash do `ConferenciaDePrecos::REESCRITA`.
      def reescrever(reply, pedido)
        input = @prompt.input + [PromptParts::Mensagem.montar('assistant', reply), PromptParts::Mensagem.montar('user', pedido)]
        raw = @cliente.create(model: Config::ANSWERER_MODEL, instructions: @prompt.instructions, input: input,
                              schema: ConferenciaDePrecos::REESCRITA, reasoning_effort: Config::ANSWERER_REASONING_EFFORT)
        JSON.parse(raw[:text])
      end

      # A FALA NÃO PROMETE PARA DEPOIS NEM CONTRADIZ A COTAÇÃO QUE FECHOU (#510, #511). Só no atendimento do Agente
      # de Cotação. A cotação que corre é lida AQUI, antes do modelo: é o estado que ele vai ler.
      def conferencia_da_fala
        return nil unless @trust_instruction && @delivery && @agent.agent_type == 'insurance_quote'

        conversa = @delivery.conversation&.id
        ConferenciaDaFala.new(conversa: conversa, cotacao_no_inicio: ConferenciaDaFala.cotacao_correndo(conversa))
      end

      # Se a fala dispara um sinal da `ConferenciaDaFala`, o modelo reescreve UMA vez, com as ferramentas do turno
      # (a promessa se resolve consultando agora). Sai a reescrita, mesmo que ainda dispare; sem reescrita
      # utilizável, sai a fala original. O log leva só os sinais.
      def conferir_fala(parsed)
        sinais = sinais_da_fala(parsed)
        return parsed if sinais.empty?

        registrar_fala('reescrita pedida', sinais)
        reescrita = reescrever_fala(parsed['reply'], @conferencia_da_fala.pedido(sinais))
        return parsed unless reescrita.is_a?(Hash) && reescrita['reply'].to_s.strip.present?

        restantes = sinais_da_fala(reescrita)
        registrar_fala('reescrita ainda dispara', restantes) if restantes.any?
        # A REESCRITA NÃO APAGA A ESCALADA (achado da revisão). O pedido leva só o TEXTO da fala, e o
        # modelo devolve o schema inteiro: sem isto, uma fala que escalava voltava com `should_handoff`
        # falso, o cliente lia "alguém assume" e ninguém assumia.
        return reescrita unless parsed['should_handoff'] == true

        reescrita.merge('should_handoff' => true, 'handoff_reason' => parsed['handoff_reason'])
      rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError => e
        registrar_fala("reescrita falhou #{e.class}", sinais)
        parsed
      end

      def sinais_da_fala(parsed)
        return [] if @conferencia_da_fala.nil? || parsed.nil?

        # O que a fala diz, a própria Lia declara na resposta (`leitura_da_fala`); a conferência cruza com o estado.
        @conferencia_da_fala.sinais(parsed['leitura_da_fala'], ferramentas_no_turno: @ferramentas_no_turno.to_i,
                                                               escalou: parsed['should_handoff'] == true)
      end

      def registrar_fala(motivo, sinais)
        Rails.logger.warn("[autonomia][conferencia_da_fala] #{motivo} conversa=#{@delivery.conversation&.id} " \
                          "sinais=#{Array(sinais).join(',')}")
      end

      # A reescrita da fala: a mesma instrução, a conversa do turno, a fala e o pedido, COM as ferramentas.
      def reescrever_fala(reply, pedido)
        input = @prompt.input + [PromptParts::Mensagem.montar('assistant', reply), PromptParts::Mensagem.montar('user', pedido)]
        raw = @cliente.create_with_tool_executor(
          model: Config::ANSWERER_MODEL, instructions: @prompt.instructions, input: input,
          schema: schema_da_resposta, reasoning_effort: Config::ANSWERER_REASONING_EFFORT, tools: answer_tools
        ) { |calls| execute_tool_calls(calls) }
        JSON.parse(raw[:text])
      end

      # Cinto e suspensório: o Retriever já degrada para [] em erro de embedding/provider
      # (resiliência do Testar). Este rescue defensivo garante que NENHUMA exceção inesperada
      # de retrieval suba — sem KB ou com IA de embedding fora, o Testar nunca dá 500: o
      # generate segue com snippets=[] e o agente responde pela instrução ou pede handoff.
      def retrieve_snippets
        # C3 (custo): agente declarado SEM base (`with_knowledge=false` explícito) pula o retrieval
        # inteiro — não paga embedding por mensagem nem usa entries residuais de uma base antiga.
        # Default histórico preservado: chave ausente = COM base (retrieval roda normalmente).
        return [] if @agent.knowledge_disabled? && @care_id.nil?

        # #2487: o turno normal chama a busca como sempre; só a resposta a um comentário passa o cuidado.
        retriever = Retriever.new(**{ agent: @agent, care_id: @care_id }.compact)
        # #2850: sem o vetor da pergunta, aceita os trechos só pela palavra, sem distância. Quem decide se servem é o modelo:
        # a resposta que ele diz vir da base mantém a confiança declarada (decisão do Rodrigo, 09/11).
        com_fixos(retriever.retrieve(@retrieval_query, top_k: Config::ANSWER_TOP_K, por_palavra_sem_vetor: true))
      rescue Autonomia::Agents::Retriever::RetrievalError
        # #14 — falha de INFRA. Operate (instrução-dirigido): NÃO silencia o bot — degrada p/ [] e
        # segue pela instrução. Fluxo GATEADO (Guia/copiloto): re-levanta → `answer` faz handoff seguro.
        raise unless @trust_instruction
        []
      rescue StandardError => e
        Rails.logger.warn("[autonomia][answerer] retrieve degraded agent=#{@agent.id} #{e.class}")
        []
      end

      # Os fixos vêm primeiro e não se repetem; o total segue o teto da resposta, então quem sai é o
      # trecho de menor nota da busca.
      def com_fixos(achados)
        return achados if @fixos.empty?

        ids = @fixos.map(&:id)
        (@fixos + achados.reject { |trecho| ids.include?(trecho.id) }).first(Config::ANSWER_TOP_K)
      end

      def log_retrieval(snippets, parsed)
        ids = snippets.map(&:id)
        Rails.logger.info({
          event: 'autonomia.agents.retrieval', agent_id: @agent.id, feature: @feature,
          retrieval_query_overridden: Array(@retrieval_query) != [@query],
          retrieved_snippet_ids: ids, used_snippet_ids: ids & Array(parsed&.dig('used_snippet_ids')),
          model_handoff: parsed&.dig('should_handoff') == true,
          answered_from_knowledge: parsed&.dig('answered_from_knowledge') == true,
          generation_failed: parsed.nil?
        }.to_json)
      end

      # Roda o LLM (síncrono, schema, gpt-6.2-sol) e devolve o hash parseado, ou nil em qualquer
      # falha de IA (credencial vazia, erro do cliente, timeout, JSON inválido) -> handoff seguro.
      def generate(snippets)
        credential = Crm::Ai::CredentialResolver.new(account: @agent.account).resolve
        return sem_credencial if credential.blank?

        # O prompt e o cliente ficam na instância: a reescrita pedida pela conferência de preços os reusa.
        @prompt = montar_prompt(snippets)
        @cliente = Crm::Ai::ResponsesClient.new(credential: credential, feature: @feature, account: @agent.account, **opcoes_do_cliente)
        raw = @cliente.create_with_tool_executor(
          model: Config::ANSWERER_MODEL,
          instructions: @prompt.instructions,
          input: entrada_do_modelo,
          schema: campos_do_turno.reduce(schema_da_resposta) { |base, campo| campo.schema(base) },
          reasoning_effort: @esforco,
          tools: answer_tools,
          **@laco,
          **{ timeout: (PROVA_TIMEOUT_S if @prova), leitura: leitura_no_turno,
              ouvinte: ouvinte_do_operador, primeira_ferramenta: @delivery&.volta&.ferramenta(answer_tools) }.compact
        ) { |calls| execute_tool_calls(calls).tap { |saidas| guardar_para_a_volta(saidas) } }
        insistir_na_volta(resposta_do_modelo(raw[:text]).tap { |parsed| campos_do_turno.each { |campo| campo.ler(parsed) } }) # #4148
      rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError => e
        ia_indisponivel(e)
      end

      # Quem pede um campo a mais na resposta: a marcação num story (#4011), a volta do seguro (#4148) e os avisos da equipe (#4010).
      # Vazio, o schema é o de sempre.
      def campos_do_turno = @delivery&.campos_do_turno.to_a

      # #3225: a leitura da mensagem que o cliente manda no meio do turno (`Operate::LeituraNoTurno`), que o Responder deixa
      # no contexto de entrega, só no atendimento com a flag. Sem ela, o laço e o pedido ao modelo ficam os de antes.
      def leitura_no_turno
        @delivery&.leitura
      end

      # #4082: o começo do pedido do Guia (`operador`) é o mesmo em toda conta com a mesma instrução, e não leva dado dela:
      # com uma chave de cache só, a pergunta de uma conta deixa quente a da outra. Os demais agentes ficam com a da conta.
      def opcoes_do_cliente
        { max_retries: (0 if @prova), cache_key_scope: (:feature if @operador) }.compact
      end

      # #4083: o Guia mostra a resposta enquanto ela é escrita. Só ele tem `operador`: nos demais, a ida é a de sempre.
      def ouvinte_do_operador = @operador.try(:ao_vivo)

      # O texto do modelo como hash, ou nil se não for objeto JSON (ex.: "[]") -> handoff seguro, nunca 500.
      # #3237: a busca na web põe `utm_source=openai` nos links; sai aqui, antes de a resposta ir a qualquer caminho.
      # #3279: o contratado com a busca limitada (`sites_da_busca`) tem na instrução onde e como o link vai; a citação
      # automática da busca, no meio da frase, sai inteira.
      # #4184: no turno em que o agente consultou o seguro do cliente, a citação da busca também sai.
      # #4083: no Guia (`operador`) o link continua clicável, como apareceu enquanto ele escrevia.
      def resposta_do_modelo(texto)
        parsed = JSON.parse(texto)
        return nil unless parsed.is_a?(Hash)

        sem_citacao = Contratados.sites_da_busca(@agent).present? || (:da_busca if @consultou_o_seguro)
        parsed.slice('reply')
              .transform_values { |reply| LinkSemMarca.limpar(reply, sem_citacao: sem_citacao, clicavel: @operador.present?) }
              .then { |limpo| parsed.merge(limpo) }
      end

      # A entrada do PromptBuilder e o aviso de que é um teste sem ferramentas (a prova) ou uma sugestão que só consulta.
      def entrada_do_modelo
        return @prompt.input + Tools::SoConsulta.aviso(ferramentas_ligadas, true) if @so_consulta
        return @prompt.input unless @prova

        @prompt.input + [PromptParts::Mensagem.montar('developer', AVISO_DA_PROVA)]
      end

      def montar_prompt(snippets)
        PromptBuilder.new(agent: @agent, query: @query, history: @history, snippets: snippets, images: @images,
                          documents: @documents, audience: @audience, contexto_do_turno: @contexto_do_turno,
                          memoria: @memoria, interacao: @interacao == true, mensagem_do_dono: @trust_instruction == true,
                          localizacao: @localizacao == true, seguro: consulta_o_seguro?)
      end

      # #4204: só no turno em que a ferramenta vai junto.
      def consulta_o_seguro?
        !sem_ferramentas? && enabled_agent_tools.any? { |tool| tool.slug == Tools::Native::SegurosDoCliente::SLUG && tool.native? }
      end

      def sem_ferramentas? = @prova || FormatoDoComentario.comentario?(@formato)

      # Só a classe: a mensagem pode ecoar o prompt (a da OpenAI repete trecho do pedido), e o
      # `ResponsesClient::Error` não carrega código à parte. O status HTTP e o código da OpenAI já
      # saem no log do próprio cliente (`[crm][ai][openai_error]`); aqui fica de quem foi a falha (#941).
      def ia_indisponivel(erro)
        Rails.logger.warn("[autonomia][answerer] ia indisponivel agent=#{@agent.id} feature=#{@feature} #{erro.class}")
        # #4082 — só o Guia (`operador`) diz à pessoa por que não respondeu. No atendimento, o cliente não tem o que fazer.
        @motivo_da_falha = ::Autonomia::Guide::MotivoDaIa.do_erro(erro) || ::Autonomia::Guide::MotivoDaIa.do_texto(erro) if @operador
        nil
      end

      def sem_credencial
        @motivo_da_falha = ::Autonomia::Guide::MotivoDaIa::SEM_CHAVE if @operador
        nil
      end

      # O agente de cotação declara, na própria resposta, o que a fala diz (`ConferenciaDaFala::SCHEMA_DA_RESPOSTA`).
      def schema_da_resposta
        return ConferenciaDaFala::SCHEMA_DA_RESPOSTA if @conferencia_da_fala

        # #4082: o Guia (`operador`) diz os botões na própria resposta, sem gastar uma ida ao modelo com cada um.
        return ::Autonomia::Guide::BotoesDaResposta.schema if @operador
        return PromptBuilder::ANSWER_SCHEMA_COM_LOCALIZACAO if @localizacao

        @interacao ? PromptBuilder::ANSWER_SCHEMA_COM_INTERACAO : PromptBuilder::ANSWER_SCHEMA
      end

      def answer_tools
        return if sem_ferramentas?

        tools = []
        tools.concat(Array(Crm::Ai::WebSearch.tools(sites: Contratados.sites_da_busca(@agent)))) if web_search_permitida?
        tools.concat(enabled_agent_tools.map(&:openai_schema))
        tools.concat(enabled_specialists.map(&:openai_schema))
        # #4082: cada ferramenta do Guia (`operador`) leva o que ele diz a quem está esperando.
        tools.map! { |tool| ::Autonomia::Guide::FalaNaFerramenta.em(tool) } if @operador
        tools.presence
      end

      # BUSCA WEB FORA DO AGENTE DE COTAÇÃO (#397). A instrução dele proíbe responder cobertura,
      # franquia, carência ou exclusão DE MEMÓRIA: a resposta vem da cláusula que
      # `consultar_condicoes_gerais` devolve, com o nome da seguradora, ou não vem. Com `web_search`
      # no catálogo o modelo tem uma TERCEIRA fonte para a mesma pergunta — texto de internet, sem
      # cláusula e sem seguradora — e a regra deixa de ter como ser cumprida. A guarda mora aqui, e
      # não no Responder, para valer em TODO caminho (atendimento, Testar, copiloto): o Testar
      # precisa mostrar o mesmo agente da produção. Os demais tipos de agente seguem com a busca.
      def web_search_permitida?
        @allow_web_search && @agent.agent_type != 'insurance_quote'
      end

      # Ferramentas visíveis ao PRINCIPAL: as do agente MENOS as reservadas por um especialista
      # habilitado (#311). É isso que mantém o contexto do principal limpo — ele não precisa conhecer
      # a ferramenta de cotação, só saber que existe um especialista para o assunto. A reserva é a de
      # `Specialist#ferramentas_do_sistema` (a do deploy para os especialistas do Agente de Cotação).
      def enabled_agent_tools
        @enabled_agent_tools ||= begin
          reserved = enabled_specialists.flat_map(&:ferramentas_do_sistema).map(&:to_s).to_set
          # #1630: o turno da passagem não recebe as ferramentas que passam a conversa adiante.
          sem_passar = @delivery.try(:turno_da_passagem?)
          Tools::SoConsulta.entre(ferramentas_ligadas, @so_consulta).reject do |tool|
            reserved.include?(tool.slug) || (sem_passar && tool.passa_a_conversa?) || fora_do_atendimento?(tool)
          end
        end
      end

      def ferramentas_ligadas = @ferramentas_ligadas ||= Tools::Bound.for_agent(@agent)

      # #3824: a memória sob demanda é do turno com a instrução do atendimento (o atendimento e o Testar). O Copiloto
      # roda o mesmo agente para sugerir à equipe, sem ela, e fica sem a ferramenta, como fica sem a interação. Em grupo
      # ela não existe (o que um participante pergunta não traz o que outro disse); no Testar, sem conversa, aparece.
      # #4030: os seguros do cliente, igual, e só na conversa em que dá para saber de que número ele escreve, na corretora que já
      # guardou algum seguro.
      def fora_do_atendimento?(tool)
        return false unless Tools::Registry::PELA_FLAG.map(&:slug).include?(tool.slug) && tool.native?
        return true unless @trust_instruction
        return false if @delivery.blank?
        return !Tools::Native::SegurosDoCliente.no_turno?(@delivery.conversation) if tool.slug == Tools::Native::SegurosDoCliente::SLUG

        !HistoricoDoCliente.disponivel?(@delivery.conversation)
      end

      # SÓ OS QUE ATENDEM NESTA CONTA (`Builder.disponivel?`): o especialista de um ramo que a corretora não cota
      # fica fora da lista da Lia, e não reserva nada. As ferramentas dele também ficam fora do catálogo do agente
      # (`Builder.ferramentas_mantidas`), e por isso a consulta de CEP não aparece para a Lia sem residencial.
      # TEMA 14 (#1434): o vínculo com um ajudante (o especialista que aponta para outro agente) só entra quando
      # `Ajudantes.disponivel?` deixa: Fase 2 ligada, ajudante ligado, interno e da mesma conta.
      def enabled_specialists
        @enabled_specialists ||= @agent.specialists.enabled.order(:id).select do |specialist|
          next ::Autonomia::Agents::Ajudantes.disponivel?(specialist) if specialist.delegado?

          ::Autonomia::Insurance::QuoteAgent::Builder.disponivel?(specialist)
        end
      end

      def execute_tool_calls(calls)
        @ferramentas_no_turno = @ferramentas_no_turno.to_i + Array(calls).size
        tools_by_slug = enabled_agent_tools.index_by(&:slug)
        specialists_by_function = enabled_specialists.index_by(&:function_name)
        repetidas = @uma_escrita&.repetidas(calls, tools_by_slug, specialists_by_function) || {}
        disparar_consultas(Array(calls).reject { |call| repetidas.key?(call) }, tools_by_slug, specialists_by_function)
        saidas_das_chamadas(calls, repetidas, tools_by_slug, specialists_by_function) + mensagens_novas_da_pessoa
      end

      # O Guia (quem chama com `operador`) pode receber, no meio do trabalho, outra mensagem da pessoa. Ela entra
      # depois das saídas desta rodada, como fala dela, e o modelo decide na próxima ida o que fazer — parar, mudar
      # o caminho ou seguir. Atendimento não tem `operador`: nada muda.
      def mensagens_novas_da_pessoa
        return [] unless @operador.respond_to?(:mensagens_novas)

        novas = @operador.mensagens_novas
        return [] if novas[:textos].empty?

        # Cada fala vem logo depois da tela em que a pessoa a escreveu, quando ela mudou de tela ou de seleção (#4197).
        falas = novas[:textos].zip(novas[:telas].to_a).flat_map { |texto, tela| [tela, texto].compact }
        [PromptParts::Mensagem.montar('developer', AVISO_DE_MENSAGEM_NOVA),
         (PromptParts::Documentos.mensagem(novas[:documentos]) if novas[:documentos].any?)].compact +
          falas.map { |texto| PromptParts::Mensagem.montar('user', texto) }
      end

      def saidas_das_chamadas(calls, repetidas, tools_by_slug, specialists_by_function)
        Array(calls).map do |call|
          inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          @operador.try(:comecar_chamada, call)
          output = executar_chamada(call, repetidas, tools_by_slug, specialists_by_function)
          registrar_chamada(call, output, inicio)
          saida = output.to_s.truncate(tools_by_slug[call['name'].to_s]&.max_saida || Tools::Bound::MAX_OUTPUT_CHARS)
          # #1479: só a saída de ferramenta (HTTP, sistema) pode trazer endereço para o botão; a de especialista ou
          # ajudante não (pode repetir o que o cliente disse).
          (@saidas_do_turno ||= []) << saida if @interacao && ferramenta_do_sistema?(call, tools_by_slug, specialists_by_function)
          { type: 'function_call_output', call_id: call['call_id'], output: saida }
        end
      end

      # Uma chamada do modelo -> a saída. #2918: a travada pela `UmaEscritaPorTurno` não roda e conta como recusa (o portão
      # do Copiloto e de quem chama sem `trust_instruction` a vê); a que rodou só trava a próxima escrita sem recusa.
      def executar_chamada(call, repetidas, tools_by_slug, specialists_by_function)
        tool = tools_by_slug[call['name'].to_s]
        @consultou_o_seguro ||= tool&.slug == Tools::Native::SegurosDoCliente::SLUG
        return repetidas[call].tap { |saida| anotar_leitura(tool, saida, recusou: true) } if repetidas.key?(call)

        recusas_antes = Tools::Recusa.registradas
        output = dispatch_tool_call(call, tools_by_slug, specialists_by_function)
        situacao = ler_saida_pronta(tool, output) if ferramenta_do_sistema?(call, tools_by_slug, specialists_by_function)
        recusou = Tools::Recusa.registradas > recusas_antes
        anotar_leitura(tool, output, recusou: recusou, situacao: situacao)
        @uma_escrita&.concluir(call, tools_by_slug, specialists_by_function, recusou: recusou)
        output
      end

      # A chamada foi a uma ferramenta do agente, e não a um especialista ou ajudante (que tem a precedência no despacho).
      def ferramenta_do_sistema?(call, tools_by_slug, specialists_by_function)
        nome = call['name'].to_s
        specialists_by_function[nome].nil? && tools_by_slug.key?(nome)
      end

      # Só a ferramenta direta do principal muda a leitura; o Guia e as consultas internas mantêm a regra anterior.
      def ler_saida_pronta(tool, output)
        return if @operador

        situacao = tool.situacao_da_pronta(output)
        if situacao == 'nao_consegui_consultar'
          Tools::Recusa.registrar(
            'consulta_pronta_indisponivel', slug: tool.slug, agente: @agent, conversa: Tools::Recusa.conversa_de(@delivery)
          )
        end
        situacao
      end

      # DADO DE SISTEMA NO TURNO (#1361). Quem diz que a chamada recusou é o registro de recusas (`Tools::Recusa`),
      # nunca o texto da saída. A promessa da ferramenta assíncrona ("consulta iniciada") não é dado, e saída vazia
      # ou com erro também não. A busca na web não passa por aqui: quem a executa é a OpenAI.
      def anotar_leitura(tool, output, recusou:, situacao: nil)
        @recusa_no_turno = true if recusou
        return if recusou || tool&.async? || tool&.consulta_em_andamento?(output) || saida_sem_dado?(output)
        return if %w[pedido_invalido nao_consegui_consultar].include?(situacao)

        @dado_de_sistema = true
      end

      # Vazia ("", "{}", "[]", "null") ou um JSON com `error` no topo: o formato da própria Recusa, que um
      # sistema externo pode devolver com HTTP 200 sem passar pelo registro. A conferência é da estrutura.
      def saida_sem_dado?(output)
        texto = output.to_s.strip
        return true if texto.empty?

        dado = JSON.parse(texto)
        dado.blank? || (dado.is_a?(Hash) && dado.key?('error'))
      rescue JSON::ParserError
        false
      end

      # #1430 (desenho D): as consultas HTTP em segundo plano da rodada saem TODAS antes de o turno esperar qualquer uma
      # (`Tools::Bound#disparar`), numa janela que é desta rodada; a execução de cada chamada toma a sua. O especialista
      # tem a precedência do despacho.
      def disparar_consultas(calls, tools_by_slug, specialists_by_function)
        Tools::ConsultaNoTurno.nova_rodada(@delivery) if @delivery
        Array(calls).each do |call|
          nome = call['name'].to_s
          tools_by_slug[nome]&.disparar(call, turno: @delivery) unless specialists_by_function.key?(nome)
        end
      end

      # O turno se apoia em dado que um sistema devolveu agora (agenda, estoque, especialista, HTTP) e nenhuma
      # ferramenta recusou. Vale como base no portão do Testar e do Copiloto. O Guia (`operador`) fica fora: ele
      # tem regra própria (`leu_a_conta?`, `guia_com_resposta?`).
      def leu_dado_de_sistema?
        @operador.nil? && @dado_de_sistema == true && @recusa_no_turno != true
      end

      # O registro de diagnóstico do Guia (#861): quem tem `operador` anota o que chamou. O atendimento
      # não tem, e nada muda para ele.
      def registrar_chamada(call, output, inicio)
        return unless @operador.respond_to?(:registrar_chamada)

        @operador.registrar_chamada(call, output, ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round)
      end

      def dispatch_tool_call(call, tools_by_slug, specialists_by_function)
        name = call['name'].to_s
        specialist = specialists_by_function[name]
        return run_specialist(specialist, call) if specialist.present?

        tool = tools_by_slug[name]
        return tool.execute(call, delivery: @delivery, operador: @operador) if tool.present?

        Tools::Recusa.para_modelo('tool_not_available', slug: Tools::Recusa.slug_conhecido(name, @agent),
                                                        delivery: @delivery, agente: @agent)
      end

      # O especialista devolve TEXTO (nunca levanta — ver Specialists::Runner). Vai direto como saída
      # da função: prosa, ou os fatos rotulados do especialista de cotação, com que o principal escreve.
      # O especialista recebe a MESMA conversa e os MESMOS documentos que o principal (entrega 1):
      # o bilhete deixa de ser a única fonte do que o cliente disse.
      def run_specialist(specialist, call)
        args = JSON.parse(call['arguments'].presence || '{}')
        return consultar_ajudante(specialist, args) if specialist.delegado?

        Specialists::Runner.new(specialist: specialist, request: args[Specialist::REQUEST_PARAM],
                                delivery: @delivery, history: @history, documents: @documents, so_consulta: @so_consulta).call
      rescue JSON::ParserError
        Tools::Recusa.para_modelo('invalid_tool_arguments', slug: call['name'], delivery: @delivery,
                                                            agente: @agent)
      end

      # TEMA 14 (#1434): a consulta ao ajudante é o MESMO Runner, com dois tetos por resposta (consultas e prazo,
      # `Ajudantes::Orcamento`). Passou do teto, a consulta não roda e o modelo lê "responda com o que tem". A volta é a
      # resposta do ajudante cercada como dado (`Specialists::Ajudante`).
      def consultar_ajudante(vinculo, args)
        limite = @orcamento_dos_ajudantes.reservar
        return Ajudantes.recusar_por_limite(vinculo: vinculo, limite: limite, delivery: @delivery) if limite

        prazo = [Ajudantes::PRAZO_DA_CONSULTA, @orcamento_dos_ajudantes.restante].min
        runner = Specialists::Runner.new(specialist: vinculo, request: args[Specialist::REQUEST_PARAM], delivery: @delivery,
                                         history: @history, documents: @documents, prazo: prazo, so_consulta: @so_consulta)
        Specialists::Ajudante.new(vinculo: vinculo, delivery: @delivery).consultar(runner)
      end

      def build_result(parsed, snippets)
        self_conf = clamp(parsed['confidence'].to_f)
        used = used_knowledge(parsed['used_snippet_ids'], snippets, parsed)
        answered = parsed['answered_from_knowledge'] == true
        reply_present = parsed['reply'].to_s.strip.present?

        # Coerência (P1): reply nil/handoff NÃO pode ser rotulado como vindo do conhecimento.
        # Corrige o bug de rotulagem (T01/T06: reply=null+handoff vinham com answered=true, conf 0,95).
        # Chave SÓ no reply_present (a recusa/handoff não tem reply utilizável). NÃO acoplar a
        # used.any?: um grounded legítimo pode ter answered_from_knowledge=true e mesmo assim
        # used_snippet_ids vazio/incompleto (o modelo às vezes responde certo e esquece de ecoar os
        # ids); rebaixar esse caso para false zerava o rótulo de grounding correto e a citação de fonte.
        answered = false unless reply_present

        # P2.2(c): SÓ quando o agente NÃO tem KB, exigir fonte real (snippet) ou âncora na instrução
        # para sustentar answered. Em agente COM KB mantém o cuidado T01/T06 (não acoplar a used).
        grounded_by_instruction = answered && reply_present && !refusal_no_info?(parsed)
        answered = false if !agent_has_kb? && used.empty? && !grounded_by_instruction

        confidence = anchored_confidence(self_conf, parsed, snippets, used, reply_present, grounded_by_instruction)
        # P2.2(b): sem fonte real e sem âncora, remover a frase de grounding ("nosso material") da reply.
        reply = sanitize_grounding_phrase(parsed['reply'], used, grounded_by_instruction)

        if handoff?(parsed, confidence, answered, used, snippets, reply_present, grounded_by_instruction)
          handoff_result(parsed, confidence, used)
        else
          AnswerResult.new(
            reply: reply, confidence: confidence,
            handoff: { should: false, reason: nil },
            used_knowledge: used, answered_from_knowledge: answered,
            raw_reply: parsed['reply']
          )
        end
      end

      # P2.1 — CONFIANÇA ANCORADA no sinal real de retrieval, combinada com o self-report (nunca o INFLA: usa
      # min). `neighbor_distance` (gem neighbor) vem em cada snippet recuperado; aqui derivamos a menor distância
      # dos snippets que o modelo declarou usar (fallback: todos os recuperados). NÃO altera o teto do portão,
      # apenas REBAIXA confiança quando nada relevante foi recuperado e a resposta não veio da instrução.
      def anchored_confidence(self_conf, parsed, snippets, used, reply_present, grounded_by_instruction)
        # Cinto avaliado aqui (única passada com `used`+flags) e memorizado no ivar p/ o ramo direto
        # do handoff? — instância é por-resposta, sem estado entre chamadas.
        @unanchored_business_claim = unanchored_business_claim?(parsed, used, reply_present, grounded_by_instruction)
        return self_conf unless reply_present # recusa/handoff: deixa o portão agir com o self-report
        # Guia que leu a conta neste turno responde a partir dela: "não encontrei o Pedro" depois de ler
        # os contatos é o que a conta tem, não falta de conhecimento. Sem isto o piso do "não achei"
        # (0.29) retinha a resposta certa (#593). Agente de atendimento não tem `operador`: nada muda.
        return self_conf if leu_a_conta?

        # Recusa em banda (injeção/fora-de-escopo): reply presente, mas o modelo NÃO afirma ter respondido do
        # conhecimento (answered_from_knowledge=false) e não é "não achei". NÃO rebaixar — preservaria o portão de
        # injeção (should_handoff=false + conf alta) intacto; rebaixar mandaria a recusa de injeção a handoff.
        claims_knowledge = parsed['answered_from_knowledge'] == true
        if used.empty? && refusal_no_info?(parsed)
          [self_conf, 0.29].min # "não achei" determinístico: nunca > 0.3 (resolve S01 frete 0.95)
        elsif leu_dado_de_sistema?
          # Dado que uma ferramenta devolveu neste turno (#1361): fica a confiança que o modelo declarou, sem os
          # pisos da falta de base. O "não achei" acima continua valendo: é o modelo dizendo que não tem a resposta.
          self_conf
        elsif !claims_knowledge
          # Recusa em banda (injeção/fora-de-escopo) E conhecimento geral do mundo: respeita o
          # self-report — SALVO fato do negócio afirmado sem base (cinto): piso da recusa (0.29).
          @unanchored_business_claim ? [self_conf, 0.29].min : self_conf
        elsif retrieval_strong?(snippets, used) || grounded_by_instruction
          self_conf # ancorado em chunk forte ou em fato da instrução: respeita o self-report
        else
          [self_conf, 0.50].min # AFIRMOU conhecimento de chunk fraco/sem âncora: rebaixa p/ < threshold
        end
      end

      # true se algum snippet usado (ou, se nenhum ecoado, recuperado) está dentro do match FORTE.
      def retrieval_strong?(snippets, used)
        pool = used.any? ? snippets.select { |s| used.any? { |u| u[:id] == s.id } } : snippets
        distances = pool.filter_map { |s| s.neighbor_distance&.to_f }
        return false if distances.empty?

        distances.min <= strong_match_distance
      end

      # Limiar de match FORTE p/ ancoragem. Usa RETRIEVAL_STRONG_MATCH quando a área de RETRIEVAL o define;
      # caia para SIMILARITY_MAX_DISTANCE p/ compilar standalone (mesmo valor, 0.45).
      def strong_match_distance
        if Config.const_defined?(:RETRIEVAL_STRONG_MATCH)
          Config::RETRIEVAL_STRONG_MATCH
        else
          Config::SIMILARITY_MAX_DISTANCE
        end
      end

      def agent_has_kb?
        @agent.accepted_sources.exists? || @agent.knowledge_confidence.to_f.positive?
      end

      # Reply é uma recusa de "não tenho/não encontrei informação" (heurística determinística leve,
      # idioma pt/en). NÃO casa recusa de injeção/fora-de-escopo (essas têm texto próprio).
      def refusal_no_info?(parsed)
        text = parsed['reply'].to_s.downcase
        NO_INFO_PATTERNS.any? { |re| text.match?(re) }
      end

      # P2.2(b): se a resposta não veio de fonte real (snippet) nem de âncora na instrução, tira a frase de
      # grounding ("com base no nosso material/catálogo/base") — ela afirma uma fonte inexistente (S08).
      # #4082: só a frase sai. A quebra de linha que vinha depois dela fica, e o resto do texto não muda: juntar os espaços
      # da resposta inteira grudava os parágrafos e desmontava as listas de toda resposta sem fonte.
      def sanitize_grounding_phrase(reply, used, grounded_by_instruction)
        text = reply.to_s
        # #4082: no Guia, a frase fica como ele escreveu e como já apareceu na tela.
        return reply if text.blank? || used.any? || grounded_by_instruction || @operador

        GROUNDING_PHRASE_PATTERNS.reduce(text) do |acc, re|
          acc.gsub(re) { |frase| frase[frase.rstrip.length..].then { |fim| fim.include?("\n") ? fim : '' } }
        end.strip.presence || reply
      end

      # PORTÃO DE CONFIANÇA. handoff se: o agente pediu (should_handoff=true); OU confiança < threshold;
      # OU não conseguiu responder de fato (sem reply utilizável) e não havia conhecimento relevante.
      #
      # SEGURANÇA (P1) — recusa de INJEÇÃO não pode virar handoff: numa injeção o modelo produz uma
      # recusa curta (reply PRESENTE) com should_handoff=false e answered=false. O 3º ramo antigo
      # `(!answered && snippets.empty?)` ESCALAVA essa recusa quando o agente não tinha KB recuperada
      # (snippets vazios) — encaminhava o ataque ao humano, exatamente o que a §"Injeção" proíbe.
      # Agora o 3º ramo só dispara quando NÃO há reply utilizável (o modelo de fato não respondeu),
      # respeitando o should_handoff=false explícito de uma recusa em banda (injeção/fora de escopo).
      #
      # P2.2(a) — GATE DETERMINÍSTICO ANTI-IMPROVISO (4º ramo), condicional a agente SEM KB: se não há snippet
      # nem fato-âncora na instrução e a reply traz ESPECIFICIDADE fabricável (passo numerado, preço, horário,
      # SKU), força handoff em vez de deixar o LLM improvisar (S06). NÃO regride injeção: a recusa de injeção
      # é curta e SEM especificidade -> asks_for_specifics? falso -> não escala.
      def handoff?(parsed, confidence, answered, used, snippets, reply_present, grounded_by_instruction = false)
        return false if guia_com_resposta?(reply_present)

        model_handoff_applies?(parsed, confidence, answered, used, snippets, reply_present, grounded_by_instruction) ||
          confidence < threshold ||
          @unanchored_business_claim == true || # cinto: fato do negócio sem base NUNCA passa (Codex #118)
          (!reply_present && !answered && snippets.empty?) ||
          improvised_specifics_without_kb?(snippets, reply_present, grounded_by_instruction, parsed)
      end

      def model_handoff_applies?(parsed, confidence, answered, used, snippets, reply_present, grounded_by_instruction)
        return false unless parsed['should_handoff'] == true
        return true if explicit_handoff_reason?(parsed)

        !generic_handoff_noise?(parsed, confidence, answered, used, snippets, reply_present, grounded_by_instruction)
      end

      def generic_handoff_noise?(parsed, confidence, answered, used, snippets, reply_present, _grounded_by_instruction)
        generic_handoff_reason?(parsed) &&
          reply_present &&
          confidence >= threshold &&
          answered &&
          (used.any? || retrieval_strong?(snippets, used))
      end

      def explicit_handoff_reason?(parsed)
        EXPLICIT_HANDOFF_REASONS.include?(normalized_handoff_reason(parsed))
      end

      def generic_handoff_reason?(parsed)
        reason = normalized_handoff_reason(parsed)
        reason.blank? || GENERIC_HANDOFF_REASONS.include?(reason)
      end

      def normalized_handoff_reason(parsed)
        parsed['handoff_reason'].to_s
                                .unicode_normalize(:nfkd)
                                .encode('ASCII', invalid: :replace, undef: :replace, replace: '')
                                .downcase
                                .gsub(/[^a-z0-9]+/, '_')
                                .gsub(/\A_+|_+\z/, '')
      end

      def improvised_specifics_without_kb?(snippets, reply_present, grounded_by_instruction, parsed)
        reply_present && snippets.empty? && !grounded_by_instruction && !leu_dado_de_sistema? &&
          !agent_has_kb? && asks_for_specifics?(parsed)
      end

      # Cinto do conhecimento geral (Codex HIGH #118, 2ª rodada): reply que AFIRMA fato do negócio
      # sem estar ancorada (sem snippet usado, sem âncora, sem claim de conhecimento) força handoff
      # DIRETO no portão — independente do limite de confiança (um limite <= 0.5 tornaria só o
      # rebaixamento inócuo).
      def unanchored_business_claim?(parsed, used, reply_present, grounded_by_instruction)
        reply_present && parsed['answered_from_knowledge'] != true &&
          !grounded_by_instruction && used.empty? && !leu_a_conta? && !leu_dado_de_sistema? && business_claim?(parsed)
      end

      # O Guia (quem chama com `operador`) nunca tem a resposta trocada por "encaminhe ao
      # suporte" (#914, regra do Rodrigo de 03/10/2026). O portão existe para o agente que
      # atende CLIENTE não inventar fato do negócio; o Guia investiga com as ferramentas (conta,
      # Central, web) e a instrução manda ele responder, resolver ou dizer que não dá. Antes
      # disto, só passava quando tinha lido a conta no turno (#855); uma resposta certa tirada
      # da Central ou da web era retida e virava a oferta de suporte. Sem resposta (falha de IA
      # ou de infraestrutura) segue como antes: a tela diz que não conseguiu.
      def guia_com_resposta?(reply_present)
        reply_present && @operador.present?
      end

      # Fato lido da conta neste turno é base, como um trecho do conhecimento (#593).
      def leu_a_conta?
        @operador.present? && @operador.leu_a_conta?
      end

      # Reply que AFIRMA fato do próprio negócio (1ª pessoa, entidade-sujeito + verbo assertivo,
      # número operacional, preço) — o caso que o auto-rótulo "geral" não pode liberar.
      def business_claim?(parsed)
        text = parsed['reply'].to_s
        UNGROUNDED_BUSINESS_CLAIM_PATTERNS.any? { |re| text.match?(re) }
      end

      # Heurística leve: a reply contém especificidade fabricável (preço, horário, passo numerado, SKU)?
      def asks_for_specifics?(parsed)
        text = parsed['reply'].to_s
        SPECIFICS_PATTERNS.any? { |re| text.match?(re) }
      end

      # Handoff ⇒ NÃO respondeu do conhecimento (answered_from_knowledge=false SEMPRE).
      # Encaminhou ao humano, logo nenhuma resposta foi entregue a partir da base.
      def handoff_result(parsed, confidence, used)
        AnswerResult.new(
          reply: @agent.fallback_message.presence,
          confidence: confidence,
          handoff: { should: true, reason: parsed['handoff_reason'].presence || 'low_confidence' },
          used_knowledge: used, answered_from_knowledge: false,
          raw_reply: parsed['reply'] # melhor esforço preservado p/ o Copilot
        )
      end

      # used_snippet_ids ∩ ids dos snippets -> { id, content, source: label } (conteúdo do usuário, ok expor).
      # P3.1: quando a mensagem traz imagem e o modelo respondeu (reply presente), registrar a imagem lida
      # inline como FONTE em `used` (auditabilidade do multimodal — S14). Não há snippet.id para a imagem.
      def used_knowledge(used_ids, snippets, parsed = nil)
        ids = Array(used_ids).map(&:to_i).to_set
        used = snippets.select { |s| ids.include?(s.id) }.map do |s|
          { id: s.id, content: s.content, source: source_label(s) }
        end
        if @images.any? && parsed && parsed['reply'].to_s.strip.present?
          used << { id: nil, content: '<imagem enviada>', source: 'imagem da mensagem' }
        end
        used
      end

      def source_label(snippet)
        snippet.source&.reference.presence ||
          snippet.source&.external_link.presence ||
          "trecho ##{snippet.id}"
      end

      # Tema 6 (#1428, D3 de 30/10): o limite é o padrão, para todo agente. Ele só pesa no caminho com portão (copiloto,
      # Guia e a Lia no Testar); o atendimento nunca o teve, e o campo saiu da tela e da Central.
      def threshold
        Config::DEFAULT_CONFIDENCE_THRESHOLD
      end

      def clamp(value)
        value.to_f.clamp(0.0, 1.0)
      end

      # Handoff seguro quando a IA está indisponível OU o retrieval falhou por infra (#14): nunca
      # crash, nunca eco do prompt. `reason` vira o código curto do handoff/erro ('ai_unavailable'
      # default; 'retrieval_unavailable' quando o banco/pgvector falhou).
      def safe_handoff(reason = 'ai_unavailable')
        AnswerResult.new(
          reply: @agent.fallback_message.presence,
          confidence: 0.0,
          handoff: { should: true, reason: reason },
          used_knowledge: [], answered_from_knowledge: false,
          raw_reply: nil, error: reason
        )
      end
    end
  end
end
