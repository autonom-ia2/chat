module Autonomia
  module Guide
    # Chat do Guia da Plataforma: ancorado nos 163 fluxos (RAG), ciente de perfil, com sugestão de
    # navegação, leitura do que a conta tem e proposta de ação. Reusa o motor Autonomia (Answerer →
    # Retriever → ResponsesClient → portão de confiança). Best-effort: nunca levanta.
    #
    # O que a pessoa pediu o Guia faz durante a resposta (`executar_acao`); a ideia que é dele vira um cartão, e só o toque
    # dela, pelo controller, a executa.
    class Chat
      include Desfechos

      # `navigation`/`artigo` (singular) ficam pelo blue/green do deploy (#636): um pedido aberto
      # antes do deploy e lido depois — ou o contrário — não pode cair num campo que sumiu. São
      # sempre o PRIMEIRO item de `navigations`/`artigos`. O front novo lê as listas.
      # `graficos` (#3158): os gráficos que a `relatorio_de_atendimento` montou, com os números da ferramenta.
      # `revisao` (#3158, B8b): a revisão de conversas começada no turno; vai também na retida, porque gasta.
      # `na_conversa` (#4253): o ponto em que a mão da pessoa é necessária, como o QR Code do WhatsApp.
      # `cartoes_respondidos` (#4085): os pedidos dos cartões que a pessoa respondeu escrevendo; a tela para de perguntar.
      # `do_servidor` (#4082): o texto conta o que foi feito, porque o modelo não escreveu a resposta (`RespostaDoFeito`).
      Result = Struct.new(:text, :navigation, :navigations, :grounded, :confidence, :available, :escalate,
                          :acao, :retido, :artigo, :artigos, :execucao, :lembrancas, :tarefa, :graficos, :revisao, :na_conversa, :do_servidor,
                          :cartoes_respondidos,
                          keyword_init: true)

      # Quantas mensagens da conversa seguem junto. Eram 12 — seis idas e voltas,
      # curto demais para quem está configurando a conta e vai perguntando uma
      # coisa atrás da outra: o Guia perdia o fio no meio do assunto. A pedido do
      # Rodrigo, 20. É teto de mensagens, não de caracteres; cada uma ainda entra
      # inteira no contexto, então subir muito acima disto custa token em toda
      # pergunta. Quem corta é `Conversa#historico`, que não conta os avisos do Guia,
      # e o controller, na lista que a tela antiga manda.
      MAX_HISTORY = 20
      NAV_MIN_CONFIDENCE = 0.45

      # Quantas idas ao modelo podem sair COM ferramenta (#568). Dez, por decisão
      # do Rodrigo em 21/09/2026 — o número que ele já operava no n8n.
      #
      # Só é possível porque esta classe roda num JOB (`Autonomia::Guide::ChatJob`,
      # #572), e não na requisição. Na requisição o `rack-timeout` de produção
      # mata tudo aos 15 segundos, e cada ida ao modelo leva de 3 a 5: medido em
      # 21/09/2026, duas leituras já davam erro 500.
      #
      # Se alguém voltar a chamar isto de dentro de uma requisição, este número
      # tem que cair para 1 — senão o Guia volta a morrer em pergunta aberta.
      MAX_RODADAS = 10

      # O modelo devolveu a resposta no formato certo, com o texto em branco.
      SEM_TEXTO = 'sem_texto'.freeze

      # A etiqueta do custo do Guia na Gestão IA (#861), no grupo "Guia da Plataforma".
      FEATURE = 'guia'.freeze

      # rubocop:disable Metrics/ParameterLists -- cada argumento é uma parte distinta da pergunta (#857).
      # `registro` (#861): o diagnóstico do pedido, que o `ChatJob` grava no turno depois daqui.
      # `tela` (#934): o que a pessoa tem aberto, selecionado e filtrado (`Autonomia::Guide::Tela`).
      # `escritas_antes` (#4197): as mensagens desta pergunta escritas noutra tela, cada uma com a sua (`ChatJob#pergunta_seguinte`).
      # `turno_id` (#933): o turno da conversa, para a anotação dizer de onde veio.
      # `pedido_id`: o pedido no Redis, para a tela ver o que o Guia está fazendo e para o Guia ler o que a pessoa
      # escreveu enquanto ele trabalhava (`Contexto#mensagens_novas`).
      def initialize(account:, user:, message:, history: [], route_context: nil, route_params: {}, tela: {}, escritas_antes: [], arquivos: [],
                     registro: nil, turno_id: nil, pedido_id: nil)
        @account = account
        @user = user
        @account_user = account&.account_users&.find_by(user_id: user&.id)
        @message = message.to_s
        @history = Array(history)
        @route_context = route_context.to_s
        @route_params = route_params.to_h
        @tela = tela.to_h
        @escritas_antes = Array(escritas_antes)
        @arquivos = Array(arquivos)
        @registro = registro
        @turno_id = turno_id
        @pedido_id = pedido_id
      end
      # rubocop:enable Metrics/ParameterLists

      def perform
        return unavailable if @message.strip.blank?

        @registro&.acesso = ::Autonomia::Guide::AcessoDoTurno.new(@account_user).marca

        # O Guia nasce sozinho em conta elegível. Na primeira pergunta o manual é preparado aqui mesmo, em segundos: esta
        # classe roda num job, e a pessoa recebe a resposta em vez de um "tente de novo".
        agent = medir(:agente) { ::Autonomia::Guide::Seed.ready_agent_for(@account) || preparar_agora }
        return sem_agente if agent.nil?

        # V2 (#4082): a reescrita da busca começa já e corre enquanto o resto do preparo anda.
        reescrita = ::Autonomia::Guide::ReescritaAdiantada.new(agent: agent, mensagem: @message, historico: sanitized_history, registro: @registro)

        # V3: se o melhor fluxo recuperado é de diagnóstico (campo `diagnostic:`), lê o ESTADO REAL da
        # conta (read-only) e injeta como contexto — o Answerer explica com base no estado, não inventa.
        diagnostics = medir(:diagnostico) { diagnostic_context(agent) }

        # Cada camada no próprio lugar, e a fala sozinha no fim (#3893).
        memorias = montar_memorias(diagnostics)
        motor = ::Autonomia::Agents::Answerer.new(
          agent: agent, query: memorias.fala, memoria: memorias.blocos, history: sanitized_history,
          # A busca (`retrieval_query`) é pela pergunta como a pessoa escreveu e por ela reescrita com o assunto da
          # conversa (#3590, "e o retrovisor?"). Vem depois dos anexos: a espera por ela é a última do preparo.
          # Os fluxos da tela em que a pessoa está entram sempre: a busca pelo texto do pedido pode
          # não trazê-los (pedido longo, cheio de palavras de outro assunto).
          fixos: ::Autonomia::Guide::FluxosDaTela.para(agent, @route_context),
          # #857 — o Guia pesquisa na internet quando precisa, por decisão dele, e lê os
          # arquivos que a pessoa anexou na conversa. O que vem de fora é dado, nunca ordem.
          allow_web_search: true,
          documents: medir(:anexos) { ::Autonomia::Guide::Arquivos.new(account: @account).ler(@arquivos) } + memorias.documentos,
          retrieval_query: medir(:reescrita) { reescrita.perguntas }, vetores: vetores,
          # #568 — QUEM está perguntando. É com a permissão dela que as ferramentas
          # leem a conta e preparam a mudança; não existe permissão "do agente".
          operador: contexto,
          # Ler, olhar o que voltou e ler de novo, até dez vezes — e sempre
          # dentro do orçamento de tempo do cliente.
          max_rodadas: MAX_RODADAS,
          # O custo do Guia separado do atendimento na Gestão IA (#861).
          feature: FEATURE
        )
        result = medir(:resposta) { motor.answer }

        # A proposta nasce DENTRO da ferramenta, durante a redação — por isso é
        # lida depois. É o que acabou com o texto discordando do botão: quem
        # escreve a resposta é quem propôs a ação.
        acao = contexto.proposta

        # #13 — a resposta que FICA na conversa é a que passou pelo portão, nunca o `raw_reply`: retida (baixa
        # confiança/ungrounded), cai no fallback configurado da Guia ou em "indisponível". O texto antes do portão pode
        # ter aparecido enquanto era escrito (`AoVivo`, #4083); se o portão retém, ele sai da tela.
        text = result.reply.to_s.strip
        # Texto vazio aqui NÃO significa que o Guia está fora do ar: significa que o portão de
        # confiança reteve a resposta. O agente é semeado com `fallback_message: nil`, então o
        # portão devolve vazio, e a tela mostrava "o guia está indisponível" — a mesma frase para
        # a OpenAI fora, para o banco de vetores fora, e para "li o seu dado certinho e fui
        # censurado por não estar ancorado num fluxo do manual". Separar os dois é o mínimo para
        # alguém conseguir diagnosticar, e para a pessoa não achar que o produto caiu.
        # O que o Guia FEZ neste turno (#855) vai para a tela mesmo quando o texto
        # foi retido: a mudança já aconteceu, e a pessoa precisa ver e poder desfazer.
        execucao = contexto.execucao&.resumo_do_feito
        registrar_decisoes(result, diagnostics, text)
        veio_sem_texto(result.error || SEM_TEXTO) if text.blank?
        navs = navegacoes(result)
        falha = explicar(result.error, execucao: execucao, acao: acao) if text.blank?
        return falha if falha

        feito = pelo_feito(execucao, acao: acao, navs: navs) if text.blank?
        return feito if feito
        return retido(execucao, acao: acao, navs: navs) if text.blank?

        # #3158 — a conferência de números só registra; a resposta não muda.
        contexto.conferir_numeros(text, sanitized_history.pluck(:content) + [@message])
        Result.new(text: text, navigation: navs.first, navigations: navs, acao: acao, execucao: execucao,
                   artigo: contexto.artigos.first, artigos: contexto.artigos, lembrancas: contexto.lembrancas,
                   tarefa: contexto.tarefa, graficos: contexto.graficos.presence, revisao: contexto.revisao,
                   na_conversa: contexto.na_conversa,
                   cartoes_respondidos: contexto.cartoes_respondidos.presence,
                   grounded: result.answered_from_knowledge == true,
                   confidence: result.confidence,
                   available: true, escalate: result.handoff.to_h[:should] == true)
      rescue StandardError => e
        Rails.logger.error("[autonomia][guide][chat] account=#{@account&.id} #{e.class}: #{e.message}")
        # O erro pode vir depois de o Guia já ter mexido na conta: o que ele fez vai junto, para a tela
        # mostrar e poder desfazer — e para não oferecer "Tentar de novo", que faria tudo outra vez.
        execucao = @contexto&.execucao&.resumo_do_feito
        veio_sem_texto(e.class.name)
        pelo_feito(execucao, acao: @contexto&.proposta, navs: @contexto&.telas.to_a) || unavailable(execucao)
      end

      private

      # O manual ainda não existe nesta conta. Se não der agora, o `EnsureJob` continua tentando.
      def preparar_agora
        ::Autonomia::Guide::Seed.preparar!(@account)
      rescue StandardError => e
        Rails.logger.warn("[autonomia][guide][chat] preparo account=#{@account&.id} #{e.class}")
        @falha_do_preparo = ::Autonomia::Guide::MotivoDaIa.do_preparo(e, @account)
        @preparando = @falha_do_preparo.nil? && ::Autonomia::Guide::Seed.ensure_async_for(@account)
        nil
      end

      def sem_agente
        return preparing if @preparando

        explicar(@falha_do_preparo || ::Autonomia::Guide::MotivoDaIa.sem_chave(@account)) || unavailable
      end

      # Sem crédito, chave recusada ou conta sem chave (#4082, termo 1.6): o Guia diz o motivo e leva a quem resolve. O que
      # ele já fez no turno vai junto. Nil quando a falha não é dessas.
      def explicar(motivo, execucao: nil, acao: nil)
        resposta = ::Autonomia::Guide::MotivoDaIa.resposta(motivo, account: @account, account_user: @account_user)
        return if resposta.nil?

        @registro&.sem_resposta(motivo)
        navs = [resposta[:navigation]].compact
        Result.new(text: resposta[:text], navigation: navs.first, navigations: navs, grounded: false, confidence: nil,
                   available: true, escalate: false, execucao: execucao, acao: acao,
                   tarefa: @contexto&.tarefa, graficos: @contexto&.graficos.presence, revisao: @contexto&.revisao,
                   na_conversa: @contexto&.na_conversa)
      end

      # O vetor da mensagem, pago uma vez: serve ao diagnóstico e à resposta.
      def vetores = @vetores ||= ::Autonomia::Agents::VetoresDoTurno.new

      # #4082 — o tempo da etapa vai para o registro do pedido. Sem registro (bateria, specs), só roda o bloco.
      def medir(etapa, &) = @registro ? @registro.medir(etapa, &) : yield

      # O que vai ao modelo além da conversa. O tamanho de cada camada fica no diagnóstico do turno.
      def montar_memorias(diagnostics)
        ::Autonomia::Guide::Memorias.new(contexto: contexto, fala: @message, rota: @route_context, parametros: @route_params,
                                         tela: @tela, escritas_antes: @escritas_antes, diagnostico: diagnostics)
                                    .tap { |memorias| @registro&.medir_contexto(memorias.tamanhos) }
      end

      # Checks que expõem estado de CONFIGURAÇÃO da conta → só para administrador. Notificações são
      # preferências do próprio usuário → liberadas a qualquer perfil.
      ADMIN_CHECKS = %w[channel routing ai_agent calendar].freeze

      def admin?
        @account_user&.role.to_s == 'administrator'
      end

      # Procura nos melhores fluxos um de diagnóstico (`diagnostic:`) e roda a checagem read-only do
      # estado real da conta.
      #
      # Não há filtro de palavra decidindo se a mensagem "é um relato de problema": quem seleciona é o
      # próprio buscador, trazendo — ou não — um fluxo de diagnóstico para o assunto. Uma lista de
      # sintomas escrita à mão deixaria de fora o sintoma escrito com outras palavras, e o Guia
      # responderia pelo manual sem nunca olhar o estado real.
      def diagnostic_context(agent)
        # Best-effort: se o retrieval falhar por INFRA (#14, RetrievalError), apenas pula o diagnóstico
        # (não derruba a Guia) — o Answerer abaixo trata a mesma falha no caminho gateado (handoff seguro).
        tops = begin
          ::Autonomia::Agents::Retriever.new(agent: agent, vetores: vetores).retrieve(@message, top_k: 3)
        rescue ::Autonomia::Agents::Retriever::RetrievalError
          []
        end
        entry = tops.find { |t| campo(t.content.to_s, 'diagnostic').present? }
        return nil if entry.nil?

        check = campo(entry.content.to_s, 'diagnostic')
        return nil if check.blank?
        return nil if ADMIN_CHECKS.include?(check) && !admin?

        findings = ::Autonomia::Guide::Diagnostics.run(check, account: @account, user: @user)
        return nil if findings.nil? # checagem falhou → não injeta (não vira falso "tudo certo")

        { check: check, findings: findings }
      rescue StandardError => e
        Rails.logger.warn("[autonomia][guide][chat] diagnostic_context account=#{@account&.id} #{e.class}: #{e.message}")
        nil
      end

      def contexto
        @contexto ||= ::Autonomia::Guide::Contexto.new(account: @account, user: @user, account_user: @account_user,
                                                       registro: @registro, turno_id: @turno_id, pedido_id: @pedido_id, arquivos: @arquivos,
                                                       onde: { 'tela' => @route_context, 'parametros' => @route_params, 'contexto_tela' => @tela })
      end

      # O que o Guia decidiu, para o registro do pedido (#861). Quando o portão reteve, guarda o texto
      # que o modelo escreveu: é o que se perdia, e é por ele que se entende uma resposta que não veio.
      def registrar_decisoes(result, diagnostics, text)
        return if @registro.nil?

        @registro.decidir(
          fluxos: Array(result.used_knowledge), check: diagnostics&.dig(:check), confianca: result.confidence,
          grounded: result.answered_from_knowledge == true, escalate: result.handoff.to_h[:should] == true,
          retido: text.blank? && ::Autonomia::Guide::MotivoDaIa::TODOS.exclude?(result.error),
          resposta_retida: result.raw_reply, telas: contexto.telas, artigos: contexto.artigos,
          execution_id: contexto.execucao&.id
        )
      end

      def sanitized_history
        @history.filter_map do |h|
          role = h[:role].to_s
          content = h[:content].to_s.strip
          next if content.blank? || !%w[user assistant].include?(role)

          { role: role, content: content }
        end
      end

      # As telas dos botões (#590, #636). Valem as que o modelo escolheu com `mostrar_tela` — até
      # 5, na ordem em que ele chamou: são as únicas que sabem QUAL caixa, conversa ou agente,
      # porque ele leu a conta. Quando ele não escolhe nenhuma, fica a do fluxo do manual — que
      # leva à tela geral, como antes.
      def navegacoes(result)
        return [] if result.handoff.to_h[:should] == true
        return contexto.telas if contexto.telas.any?

        fallback = resolve_navigation(result)
        fallback ? [fallback] : []
      end

      # Sugestão de navegação extraída do MELHOR fluxo recuperado (campo nav_target do KB). Só sugere
      # quando ancorado + confiante + sem escala. A AUTORIDADE final de "pode navegar" é o FE (valida
      # route name no registry + permissão da rota). Aqui é só candidato.
      def resolve_navigation(result)
        return nil if result.handoff.to_h[:should] == true
        return nil if result.confidence.to_f < NAV_MIN_CONFIDENCE

        top = Array(result.used_knowledge).first
        return nil if top.nil?

        content = top[:content].to_s
        route = campo(content, 'nav_target')
        return nil if route.blank? || route == '—'

        # Sem `rotulo`: o mapa (`guia-produto.md`) é gerado sem acento, e o título do fluxo descreve
        # uma AÇÃO ("Criar contato"), não o nome da tela — medido em 24/09/2026, uma pergunta de
        # importar contatos ganhava o botão "Criar contato". O rótulo humano só existe quando o
        # MODELO manda um em `mostrar_tela` (#636); este é o caminho de reserva, sem `mostrar_tela`
        # nenhum — cai no rótulo genérico "Ir para a tela".
        { route_name: route, highlight: campo(content, 'highlight') }
      end

      # O gerador escreve cada campo como ITEM DE LISTA:
      #   - nav_target: `crm_kanban_index`
      # O traço faz parte do formato (scripts/guide-map/build.mjs) e é cobrado
      # pelo teste do registro no front. A primeira versão deste método ancorava
      # em "nav_target:" no começo da linha e devolvia nil nos 163 blocos — o
      # botão de navegação, o destaque e o diagnóstico morreram juntos, calados.
      # O comentário que eu escrevi virou a especificação no lugar do arquivo.
      MARCADOR_DE_LISTA = '- '.freeze

      def campo(conteudo, nome)
        prefixo = "#{nome}:"
        linha = conteudo.lines
                        .map { |l| l.strip.delete_prefix(MARCADOR_DE_LISTA).lstrip }
                        .find { |l| l.downcase.start_with?(prefixo) }
        return nil if linha.nil?

        # Fatia por posição, não por separador: valor que contenha ':' sobrevive.
        linha[prefixo.length..].to_s.delete('`').strip.presence
      end
    end
  end
end
