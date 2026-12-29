module Autonomia
  module Agents
    module Operate
      # Fase C "Operar" — RESPONDER (modelo INSTRUÇÃO-DIRIGIDO). Chamado pelo ReplyJob (após o debounce)
      # com a conversa elegível (SEM responsável + AgentInbox de agente ATIVO; status é irrelevante).
      # Monta o histórico das N últimas mensagens públicas, chama o Answerer em modo trust_instruction e:
      #   - se a resposta for o SINAL DE SILÊNCIO (`conversation_closed_for_now`) -> NÃO posta nada (fica
      #     em silêncio); é a instrução dizendo "não responda agora" (anti-loop / robôs / despedidas);
      #   - se a resposta vier vazia (falha de IA) -> SILÊNCIO (sem fallback de sistema);
      #   - caso contrário -> posta a resposta OUTGOING pelo caminho canônico (Messages::MessageBuilder
      #     com sender AgentBot espelho), igual ao Crm::FollowUps::MessageSender.
      #
      # SEM HANDOFF DE SISTEMA NA RESPOSTA: "passar para humano" é TEXTO da instrução e a resposta
      # postada não muda. O que o sinal `should_handoff` da instrução faz (#284) é fechar o ciclo do
      # ai_assignee: `conversation.bot_handoff!` (solta o espelho, abre a conversa) + evento handed_off. Com a flag
      # `agente_so_informa` (#2154), o agente não passa: o sinal vira registro e a IA de Atribuição decide depois da fala.
      #
      # ANTI-LOOP: a mensagem postada é OUTGOING (sender AgentBot), logo NUNCA é incoming e o
      # MessageListener a ignora. SEGURANÇA/IP: só o texto destinado ao cliente é postado; nunca
      # instruction/scaffold/prompt vai à mensagem/log/content_attributes — só o id do agente.
      class Responder
        # #3225: a leitura da mensagem que o cliente manda no meio do turno (Operate::NoMeioDoTurno).
        include ::Autonomia::Agents::Operate::NoMeioDoTurno
        # #4009: pessoa próxima do dono e cliente (Operate::ComPessoaProxima, Agents::QuemFala).
        include ::Autonomia::Agents::Operate::ComPessoaProxima
        # #4011: quem marcou a empresa num story (Operate::ComMarcacaoNoStory, Operate::MarcacaoNoStory).
        include ::Autonomia::Agents::Operate::ComMarcacaoNoStory
        # #4010: a venda na conversa do Instagram (Operate::NaVenda).
        include ::Autonomia::Agents::Operate::NaVenda
        # #4147: a resposta sobre o seguro só sai para quem a consulta conferiu (Operate::ComDestinoDoSeguro).
        include ::Autonomia::Agents::Operate::ComDestinoDoSeguro

        # Sinal de silêncio padrão (a instrução emite isto em vez de uma resposta). Override por agente
        # via config['silence_tokens'] (lista). Match exato após normalizar (trim + minúsculas + markdown).
        SILENCE_TOKEN = 'conversation_closed_for_now'.freeze
        # Os silêncios que são falha (motivo_do_silencio): soltam a posse do turno, que pode ser retomado (#1606).
        # `so_contexto_interno` (#1489, RecoveredHeaderNote): a resposta era só a linha de contexto interno — vale como vazia.
        SILENCIOS_DE_FALHA = %w[ia_falhou vazio so_contexto_interno].freeze
        # #1479 PR-C: teto da citação de uma oferta do agente (até 10 opções com título e descrição cabem inteiras).
        LIMITE_DA_OFERTA = 1200

        Result = Struct.new(:status, :message, :error, keyword_init: true) do
          def self.replied(message)
            new(status: :replied, message: message)
          end

          # Não postou (sinal de silêncio, IA indisponível, ou não-elegível na hora de postar).
          def self.silenced
            new(status: :silenced)
          end

          # Porta de engajamento bloqueou (#284): não postou e passou direto para humanos.
          # `error` carrega o motivo (audience | schedule).
          def self.skipped(reason)
            new(status: :skipped, error: reason)
          end
        end

        # `posse` (#1606): o valor com que o settle ficou com o turno (PosseDoTurno.valor). Vai ao ReenfileirarTurno e à
        # entrega em pedaços, para soltar só a posse que ainda é deste turno.
        def initialize(conversation:, agent_inbox:, reply_to_message_id: nil, posse: nil)
          @conversation = conversation
          @agent_inbox  = agent_inbox
          @agent        = agent_inbox.agent
          @reply_to_message_id = reply_to_message_id
          @posse = posse
        end

        # -> Result
        def perform
          parado = parado_antes_da_ia
          return parado if parado
          # #1669: uma pessoa da equipe já respondeu esta mensagem do cliente -> nem chama a IA (não gasta).
          return silencio_por_pessoa('antes_da_ia').tap { evento_da_pessoa } if pessoa_respondeu?

          # A chamada à IA (lenta) roda FORA do lock para não segurar a linha da conversa.
          # chat#1489: a linha de contexto do histórico nunca vai ao cliente, mesmo se o modelo a repetir. As duas
          # limpezas: a marca da equipe (#1669) e a linha de contexto da mensagem recuperada.
          answered = answer
          result = com_o_link_do_aviso(::Autonomia::Agents::Operate::RecoveredHeaderNote.without_notes(sem_marca_da_equipe(answered)))
          # SINAL DE SILÊNCIO da instrução -> não posta nada (IF-node "parar"). Anti-loop / automações.
          # O turno ficou mudo, mas a ferramenta assíncrona JÁ FOI ACEITA dentro dele: despacha assim
          # mesmo, com `replied: false`, para que o próprio job avise o cliente de que a consulta
          # começou. Descartar aqui deixaria o cliente sem cotação e sem explicação.
          # Sem texto utilizável (falha de IA / resposta vazia) -> SILÊNCIO, sem fallback de sistema.
          motivo = motivo_de_calar(answered, result)
          ::Autonomia::Agents::Operate::RecoveredHeaderNote.registrar_silencio(
            motivo, agent: @agent, conversation: @conversation, message_id: @reply_to_message_id
          )
          return silence_with_async(result, motivo, tratada: marcacao_sem_fala(result, motivo)) if motivo.present?

          outcome = entregar(result)
          depois_da_entrega(result, outcome)
          marcacao_respondida(result, outcome)
          outcome
        rescue ::Autonomia::Insurance::QuoteAgent::Builder::EscolhasIncompletas => e
          # ESCOLHAS INCOMPLETAS (#380): o Agente de Cotação não montou o prompt — a chave
          # `agente_de_cotacao` do config está presente e incompleta (só escrita fora do Builder produz
          # isso). A recusa é a certa (uma variável nunca chega ao modelo), mas cair só no resgate largo
          # deixava o corretor vendo silêncio em TODA conversa sem a causa em lugar nenhum além do log.
          # Registra o evento, uma vez por conversa, e segue pelo MESMO caminho de falha de sempre.
          registrar_escolhas_incompletas(e)
          falha_no_turno(e)
        rescue StandardError => e
          falha_no_turno(e)
        end

        # #2154: o turno segue depois deste Responder (a cadeia de pedaços assumiu a marca, ou o dono novo refaz o turno).
        # Quem abriu a marca (ReplyJob#settle) só a solta quando não segue.
        def turno_segue? = @turno_segue == true

        # #3211: a entrega em pedaços foi agendada neste turno. A cadeia fica com a fala (FalaEmCurso) e a solta no fim.
        def cadeia_agendada? = @cadeia_agendada == true

        # #2154: o turno desta mensagem já tem resposta do robô (a consulta de idempotência, already_replied?). O
        # ReplyJob#settle pergunta quando a posse do turno já foi tomada.
        def respondida? = already_replied?

        # #4010: para quem é da equipe, o link do aviso de que ela fala entra no fim da resposta. Calar continua calando.
        def com_o_link_do_aviso(result)
          avisos = quem_fala.avisos
          return result if avisos.nil? || result.nil? || result.error.present? || silence_signal?(result)

          interacao = ::Autonomia::Agents::Interacao.limpa(result.interacao) { |texto| avisos.sem_o_painel(texto) }
          result.com_a_fala(avisos.com_o_link(result.reply), interacao)
        end

        # A resposta do agente é o sinal de silêncio? (compara o texto inteiro, normalizado, com o(s)
        # token(s) de silêncio). A instrução é quem decide emitir o sinal; aqui o sistema só HONRA.
        def silence_signal?(result)
          reply = result&.reply.to_s
          return false if reply.blank?

          silence_tokens.include?(normalize_token(reply))
        end

        def silence_tokens
          custom = Array(@agent.config&.dig('silence_tokens')).map { |token| normalize_token(token) }.reject(&:blank?)
          custom.presence || [normalize_token(SILENCE_TOKEN)]
        end

        # Normaliza p/ comparação: minúsculas + tira espaços e aspas/crase/asterisco SÓ das pontas
        # (markdown que o modelo às vezes adiciona). NUNCA mexe nos underscores internos do token.
        def normalize_token(value)
          value.to_s.strip.downcase.gsub(/\A["'`*\s]+|["'`*\s]+\z/, '')
        end

        private

        # Falha inesperada no turno -> SILÊNCIO (sem texto de sistema). Loga a classe p/ diagnóstico, nunca
        # a mensagem. A execução assíncrona aceita nunca chega a falar com o portal: melhor não cotar do
        # que cotar e não ter como entregar.
        def falha_no_turno(error)
          Rails.logger.warn("[autonomia][operate] responder_failed agent=#{@agent.id} conv=#{@conversation.id} #{error.class}")
          descartar_cartoes('falha') unless @cartoes_enfileirados || @cadeia_agendada
          soltar_posse
          ::Autonomia::Agents::Tools::AsyncDispatcher.new(delivery: @delivery, agent: @agent).discard!
          Result.silenced
        end

        # Uma vez por conversa: a segunda mensagem do mesmo cliente não duplica o evento. A mensagem do
        # erro é só o NOME do campo que falta (`Builder.conferir_escolhas!`), nunca o valor de outra escolha — por
        # isso pode ir ao log. O EventLogger nunca levanta.
        def registrar_escolhas_incompletas(error)
          Rails.logger.warn("[autonomia][operate] escolhas_incompletas agent=#{@agent.id} conv=#{@conversation.id} campo=#{error.message}")
          return if @agent.events.skipped_escolhas_incompletas.exists?(conversation_id: @conversation.id)

          ::Autonomia::Agents::Operate::EventLogger.skipped(agent: @agent, conversation: @conversation,
                                                            reason: 'escolhas_incompletas')
        end

        # A instrução sinalizou "passar para humano" (should_handoff) -> fecha o ciclo do ai_assignee:
        # bot_handoff! (solta o AgentBot-espelho, abre a conversa, dispara CONVERSATION_BOT_HANDOFF) +
        # evento handed_off. Só enquanto o espelho ainda está no comando (ai_assignee = espelho ou
        # pending) — depois disso a conversa já foi entregue e o sinal repetido é ignorado (1 evento
        # por episódio). A guarda é rechecada DENTRO do lock (with_lock recarrega sob FOR UPDATE):
        # duas respostas concorrentes não duplicam o handoff nem o evento — a segunda encontra a
        # conversa já liberada. Sem return/break dentro do with_lock (dispararia ROLLBACK).
        # Best-effort: nunca derruba a resposta já postada.
        def handoff_if_signaled(result)
          return unless result&.handoff&.dig(:should)
          return if sem_nada_a_dizer? # #4010: quem passa é o servidor, depois da fala (NaVenda)
          return avisou_que_chama_alguem(result) if agente_so_informa?

          passar_a_conversa(result)
        end

        # O caminho de sempre do sinal (sem a flag `agente_so_informa`): bot_handoff! sob lock.
        def passar_a_conversa(result)
          released = false
          @conversation.with_lock do
            if bot_still_in_command?
              @conversation.bot_handoff!
              released = true
            end
          end
          return unless released

          ::Autonomia::Agents::Operate::EventLogger.handed_off(agent: @agent, conversation: @conversation, result: result)
          ::Autonomia::Agents::NotaDoEncaminhamento.postar(@conversation)
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] handoff_signal_failed agent=#{@agent.id} conv=#{@conversation.id} #{e.class}")
          nil
        end

        # #2154 (flag `agente_so_informa`, regra do Rodrigo de 24/10): nenhum agente nosso passa a conversa. O sinal da
        # instrução vira o registro do turno, e o agente segue atendendo. Quem decide passar é a IA de Atribuição, DEPOIS
        # que a fala saiu: na entrega de uma mensagem só (e na de voz), já saiu, e o registro e a avaliação são daqui; na
        # entrega em pedaços, é o ChunkedDeliveryJob (pela marca no meta): o registro no 1º pedaço postado, a avaliação no
        # último. Sem fala (silêncio, já respondido), nada. Sem a NotaDoEncaminhamento: a conversa não foi encaminhada; as
        # recusas ficam guardadas até a passagem, para a nota que sai quando a Atribuição de fato entrega.
        def avisou_que_chama_alguem(result)
          ::Autonomia::Agents::Tools::RecusasRecentes.guardar_ate_a_passagem(@conversation.id)
          mensagem = @entrega&.message
          return if mensagem.blank?

          aviso = ::Autonomia::Agents::AgenteSoInforma
          aviso.fala_comecou!(agent: @agent, conversation: @conversation, reason: result.handoff[:reason], message: mensagem)
          aviso.fala_terminou!(@conversation)
        end

        # Vale para todo turno do agente, o do evento da cotação inclusive (ResponderAoEvento, #3221).
        def agente_so_informa?
          ::Autonomia::Agents::AgenteSoInforma.ligada?(@conversation.account)
        end

        # A marca que faz o 1º pedaço registrar o aviso e o último pedir a avaliação (#2154), com o motivo já curado (só o
        # código da allowlist viaja no job). Vazia quando o turno não avisou ou sem a flag.
        def marca_do_aviso(result)
          return {} unless result&.handoff&.dig(:should) && agente_so_informa? && !sem_nada_a_dizer?

          motivo = ::Autonomia::Agents::Operate::EventLogger.curated_reason(result)
          { ::Autonomia::Agents::AgenteSoInforma::META => { 'motivo' => motivo } }
        end

        # A porta bloqueou (fora do público-alvo / fora do horário): o agente NÃO responde e passa a
        # conversa DIRETO para humanos — mesmo caminho do handoff sinalizado (bot_handoff! sob lock, guarda
        # rechecada com estado fresco para que duas respostas concorrentes não dupliquem) + evento
        # skipped_<motivo>, uma vez por episódio. Depois de liberada, o sinal repetido é silêncio.
        def skip_for_humans(reason)
          released = false
          @conversation.with_lock do
            if bot_still_in_command?
              @conversation.bot_handoff!
              released = true
            end
          end
          ::Autonomia::Agents::Operate::EventLogger.skipped(agent: @agent, conversation: @conversation, reason: reason) if released
          Result.skipped(reason)
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] engagement_skip_failed agent=#{@agent.id} conv=#{@conversation.id} #{e.class}")
          Result.skipped(reason)
        end

        # Espelho DESTE vínculo ainda é o ai_assignee (ou a conversa ainda está pending). Chamar só com
        # estado fresco (dentro do with_lock).
        def bot_still_in_command?
          ::Autonomia::Agents::Operate.espelho_no_comando?(@conversation, @agent_inbox)
        end

        # Escolhe o caminho de entrega (extraído do perform p/ legibilidade; mesma ordem de sempre):
        #   1) ESPELHAMENTO DE ÁUDIO (Onda 2c, gated): cliente mandou áudio neste turno + recurso
        #      ligado -> responde EM ÁUDIO (TTS). Falha de síntese -> cai no texto (nunca fica mudo).
        #   2) ENTREGA HUMANIZADA (aditiva, kill-switch): quebra em pedaços com "digitando" + pausa.
        #   3) OFF (ENV/por-agente) -> caminho CLÁSSICO de 1 mensagem (ZERO mudança de comportamento).
        # T11 (#3273): antes de todos, o turno com cartão `antes` (o PDF da cotação de auto) vai sempre em pedaços, com ou
        # sem humanização e sem voz: só a cadeia espera o PDF sair para o canal antes do texto (`CartoesAntesDaFala`).
        def deliver(result)
          return deliver_humanized(result) if cartoes_antes.any?
          return deliver_voice(result) if voice_reply_applies? && !resposta_com_link?(result)
          return deliver_humanized(result) if ::Autonomia::Agents::Config.humanize_delivery_enabled?(@agent)

          classic_deliver(result)
        end

        # Link lido em voz não serve ao cliente (não dá para tocar nem copiar do áudio). Vale para TODA resposta em voz,
        # com ou sem as opções de paridade: a resposta com link sai em texto, o caminho de fuga de sempre. A interação de
        # link (`result.interacao`) não conta: ela já sai numa mensagem própria depois do áudio. Só método de string.
        # Fora da Lia (`insurance_quote`): regra da casa, o comportamento dela não muda (o mesmo corte do item Agora). Só com quem
        # é da equipe o link do aviso sai em texto também nela (#4010), e o que o atendimento já mandou e ela manda de novo (#4247).
        def resposta_com_link?(result)
          return false if @agent.agent_type == 'insurance_quote' && quem_fala.avisos.nil? && !link_mandado_de_novo?(result)

          texto = result.reply.to_s.downcase
          texto.include?('http://') || texto.include?('https://')
        end

        def link_mandado_de_novo?(result)
          automaticas = recent_messages.select { |message| ::Autonomia::Agents::Operate::PessoaDaEquipe.automatica?(message) && !message.failed? }
          enderecos_em([result.reply]).intersect?(enderecos_em(automaticas.map(&:content)))
        end

        # O link em Markdown pode trazer o endereço também no rótulo, colado no destino: cada um conta sozinho.
        def enderecos_em(textos)
          ::Autonomia::Agents::Interacao::Enderecos.dos_textos(textos.map { |texto| texto.to_s.tr('[]()<>', ' ') })
        end

        # Caminho CLÁSSICO: 1 mensagem única (comportamento original, intocado). Usado quando a
        # humanização está OFF e como FALLBACK quando o quebrador não produz pedaço (resposta só com
        # caracteres invisíveis) — preserva paridade exata com o modo OFF.
        #
        # Lock por conversa só na hora de postar: reavalia elegibilidade com estado fresco (um humano
        # pode ter assumido durante a chamada à IA) e garante idempotência (retry do Sidekiq após post
        # não duplica). IMPORTANTE (Rails 7.1): NÃO usar return/break dentro do with_lock — dispararia
        # ROLLBACK e descartaria a mensagem recém-postada. Computa-se o Result numa variável.
        def classic_deliver(result)
          outcome = pdf_antes_no_canal # T11 (#3273): o PDF do cartão `antes` primeiro, no canal; sem ele, nil
          outcome ||= @conversation.with_lock do
            parada_na_hora_de_postar || Result.replied(post_reply!(result.reply, result.interacao, cartoes: marca_dos_cartoes))
          end

          # Fase F (ADITIVO/best-effort): só registra quando uma resposta NOVA foi postada
          # (outcome.message presente — exclui already_replied?, que devolve message nil, e
          # o caso still_eligible?==false, que virou handoff). EventLogger nunca levanta.
          if outcome.status == :replied && outcome.message.present?
            ::Autonomia::Agents::Operate::EventLogger.replied(
              agent: @agent, conversation: @conversation, result: result, message: outcome.message,
              metadata: metadata_do_turno
            )
          end
          outcome
        end

        # T11 (#3273) correção 2: no caminho clássico (o turno da passagem, os turnos de evento e a resposta sem pedaço), o
        # cartão `antes` sai sob o lock, com as guardas da hora de postar, e o turno espera o PDF sair para o canal antes do
        # texto (`CartoesAntesDaFala.esperar_no_turno`); o texto vem depois, sob o lock e com as guardas de novo, pelo
        # `post_reply!` de cada classe. -> nil para postar o texto, ou o Result de quem não posta. Sem cartão `antes` (todo
        # agente que não é o contratado Justos), nil na hora, sem consulta: o clássico de sempre.
        def pdf_antes_no_canal
          return if cartoes_antes.empty?

          parada = @conversation.with_lock { parada_na_hora_de_postar || postar_cartoes_antes! }
          return parada if parada

          @pdf_antes_tratado = true
          ::Autonomia::Agents::Operate::CartoesAntesDaFala.esperar_no_turno(@conversation, cartoes_antes,
                                                                            agent_id: @agent.id, msg: @reply_to_message_id)
          nil
        end

        # -> nil (sempre: quem chama segue para o texto).
        def postar_cartoes_antes!
          ::Autonomia::Agents::Operate::CartoesAntesDaFala.postar!(conversation: @conversation, cartoes: cartoes_antes, agent_id: @agent.id,
                                                                   sender_id: @agent_inbox.agent_bot_id, msg: @reply_to_message_id)
        end

        # T11 (#3273): os cartões `posicao: 'antes'` do turno. [] para todo agente que não é o contratado Justos.
        def cartoes_antes
          @cartoes_antes ||= ::Autonomia::Agents::Operate::CartoesAntesDaFala.antes(@delivery)
        end

        # #1479 F3: os cartões marcados no turno, para a âncora gravar (`CartoesDoTurno.marca`). {} sem cartão.
        def marca_dos_cartoes
          @marca_dos_cartoes ||= ::Autonomia::Agents::Operate::CartoesDoTurno.marca(@delivery)
        end

        # #1479 F3: depois do lock e do commit, o job que manda os cartões (e, na voz, a interação gravada no áudio) quando
        # a âncora sair. A âncora é a que este run postou ou, quando a guarda disse "já respondido" (retry), a que já
        # existe, com o que ELA gravou. Na entrega em pedaços agendada agora, quem enfileira é o ChunkedDeliveryJob, no
        # último pedaço. A resposta nova sem nada a enviar nem consulta a âncora; o retry ("já respondido") sempre a procura
        # (#3223): o comparativo do Seguro Viagem não depende de flag, e o retry não cota de novo, então nem a flag nem os
        # cartões deste run dizem se a âncora tem o que enviar. O retry cuja âncora não tem nada, com cartão
        # marcado neste run: o cartão novo não sai (`cartao_descartado` motivo=ja_respondido). Erro ao enfileirar não muda
        # o turno, porque a resposta já saiu: log com os ids e a classe, tracker e `cartao_nao_enviado` (e, com a
        # interação gravada no áudio, `interacao_nao_enviada`) motivo=erro_ao_enfileirar.
        def enfileirar_cartoes(outcome)
          return if @cadeia_agendada || (@ancora.nil? && outcome.message.present?)

          ancora = @ancora || ancora_do_retry
          return retry_sem_nada_a_enviar unless ::Autonomia::Agents::Operate::CartoesDoTurno.algo_a_enviar?(ancora)

          ::Autonomia::Agents::Operate::CartoesDoTurno.job_da(ancora).perform_later(ancora.id)
          @cartoes_enfileirados = true
        rescue StandardError => e
          erro_ao_enfileirar(e, ancora)
        end

        # O retry cuja âncora não tem nada a enviar: o cartão marcado neste run não sai. T11 (#3273): o cartão `antes` fica
        # fora da `marca` e não conta (o PDF já foi tratado pelo run que respondeu; `EntregaDaCotacao.saiu?`).
        def retry_sem_nada_a_enviar
          descartar_cartoes('ja_respondido') if marca_dos_cartoes.any?
        end

        # A âncora que um run anterior deste turno postou, ou nil. A busca (LIKE) só roda no retry ("já respondido").
        def ancora_do_retry
          ::Autonomia::Agents::Operate::CartoesDoTurno.ancora_do_turno(@conversation, @reply_to_message_id)
        end

        def erro_ao_enfileirar(error, ancora)
          @cartoes_enfileirados = true # o erro já ficou registrado; a falha do turno não registra de novo
          Rails.logger.warn("[autonomia][operate] cartoes_nao_enfileirados agent=#{@agent.id} conv=#{@conversation.id} #{error.class.name}")
          ChatwootExceptionTracker.new(error, account: @conversation.account).capture_exception
          if ::Autonomia::Agents::Operate::InteracaoDepoisDoAudio.da_ancora(ancora).present?
            ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:interacao_nao_enviada, conversation_id: @conversation.id,
                                                                                              msg: ancora.id, motivo: 'erro_ao_enfileirar')
          end
          return if ancora && ::Autonomia::Agents::Operate::CartoesDoTurno.da_ancora(ancora).empty?

          ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:cartao_nao_enviado, conversation_id: @conversation.id,
                                                                                         msg: ancora&.id, motivo: 'erro_ao_enfileirar')
        end

        # #1479 F3: o turno não respondeu (silêncio, falha) e tinha cartão marcado: ele não sai, e o descarte fica no
        # registro (só ids e o motivo), para não sumir calado.
        def descartar_cartoes(motivo)
          return if Array(@delivery&.cartoes).empty?
          return if @pdf_antes_tratado && marca_dos_cartoes.empty? # T11: o cartão `antes` já saiu (ou já foi descartado)

          ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:cartao_descartado, conversation_id: @conversation.id,
                                                                                        agent: @agent.id, msg: @reply_to_message_id,
                                                                                        motivo: motivo)
        end

        # As guardas da hora de postar, na ordem de sempre, chamadas DENTRO do lock (estado fresco). -> o Result de quem
        # não posta (silêncio, ou `replied(nil)` quando um settle anterior já respondeu) ou nil para postar. É um método,
        # não um bloco: o `return` aqui não sai do with_lock.
        def parada_na_hora_de_postar
          return silencio_por_inelegibilidade unless still_eligible?
          return silencio_por_turno_superado if turno_superado?
          return silencio_por_respondida_junto('na_entrega') if respondida_junto? # #3225: outro turno leu e respondeu esta
          return Result.replied(nil) if already_replied? # um settle anterior já entregou (retry): não é silêncio
          return silencio_por_pessoa('na_entrega') if pessoa_respondeu?

          silencio_por_destino_mudado # #4147
        end

        # ESPELHAMENTO DE ÁUDIO: só quando o cliente mandou áudio NESTE turno (media.transcripts) e o
        # recurso está ligado (ENV/por-agente). Caso contrário, fluxo de texto normal.
        def voice_reply_applies?
          media.transcripts.any? && ::Autonomia::Agents::Config.voice_reply_enabled?(@agent)
        end

        # Sintetiza a resposta em áudio (TTS) e posta como mensagem outgoing SÓ-ÁUDIO. A síntese (lenta)
        # roda FORA do lock; o lock só posta. Falha/áudio vazio -> cai no texto (post_reply!), nunca mudo.
        def deliver_voice(result)
          audio = synthesize_audio(result.reply) # fora do lock; nil em falha
          outcome = @conversation.with_lock do
            # Sem áudio (falha na síntese) -> fallback texto.
            parada_na_hora_de_postar || Result.replied(post_voz_ou_texto!(audio, result))
          end
          if outcome.status == :replied && outcome.message.present?
            ::Autonomia::Agents::Operate::EventLogger.replied(agent: @agent, conversation: @conversation, result: result,
                                                              message: outcome.message, metadata: metadata_do_turno)
          end
          outcome
        end

        # Sem áudio (falha na síntese) -> o texto, que vira a âncora dos cartões. -> a mensagem de áudio ou a de texto.
        def post_voz_ou_texto!(audio, result)
          return post_voz!(audio, result.interacao) if audio.present?

          post_reply!(result.reply, result.interacao, cartoes: marca_dos_cartoes)
        end

        # -> bytes (opus) ou nil. NUNCA loga o texto. Fail-safe (qualquer erro -> nil -> fallback texto).
        def synthesize_audio(text)
          credential = Crm::Ai::CredentialResolver.new(account: @agent.account).resolve
          return if credential.blank?

          Crm::Ai::SpeechClient.new(credential: credential)
                               .synthesize(text,
                                           voice: ::Autonomia::Agents::Config.voice_for(@agent),
                                           instructions: ::Autonomia::Agents::Config.voice_instructions_for(@agent))
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] tts_failed agent=#{@agent.id} #{e.class}")
          nil
        end

        # #1479: só o áudio. A interação (as opções com a pergunta; o link com o rótulo no corpo) fica gravada nele e sai
        # numa mensagem própria DEPOIS que ele saiu para o canal (`InteracaoDepoisDoAudio`, pelo `EnviarCartoesJob`): o
        # áudio vai com 2 s de espera, e a interação postada junto chegava antes dele. -> a mensagem de áudio, a âncora
        # da interação e dos cartões (#1479 F3), que esperam ele sair.
        def post_voz!(audio_bytes, interacao)
          depois = ::Autonomia::Agents::Operate::InteracaoDepoisDoAudio.marca(interacao, turno: delivery.turno, conversation: @conversation)
          post_audio_reply!(audio_bytes, marca_dos_cartoes.merge(depois))
        end

        # Mensagem outgoing SÓ-ÁUDIO (espelhamento): mesmo sender/anti-loop do post_reply!, com o anexo de
        # áudio construído ANTES do save (o envio por canal dispara nos callbacks da Message outgoing).
        # `cartoes`: os cartões e a interação que o áudio grava (`post_voz!`).
        def post_audio_reply!(audio_bytes, cartoes = {})
          message = @conversation.messages.new(
            content: '',
            account_id: @agent_inbox.account_id,
            inbox_id: @conversation.inbox_id,
            message_type: :outgoing,
            sender_type: 'AgentBot',
            sender_id: @agent_inbox.agent_bot_id,
            content_attributes: {
              autonomia_agent_id: @agent.id, autonomia_reply_to_message_id: @reply_to_message_id, autonomia_voice: true, **cartoes,
              **marca_das_lidas
            }
          )
          # meta['is_voice_message']=true -> os provedores (WhatsApp Cloud etc.) enviam como ÁUDIO DE VOZ
          # (voice note), não como arquivo de áudio comum — mesmo contrato do caminho canônico do core.
          message.attachments.new(account_id: @agent_inbox.account_id, file_type: :audio,
                                  meta: { 'is_voice_message' => true }).tap do |att|
            att.file.attach(io: StringIO.new(audio_bytes), filename: 'resposta.ogg', content_type: 'audio/ogg')
          end
          message.save!
          ancora!(message, cartoes)
        end

        # #1479 F3: a mensagem que gravou os cartões (ou, na voz, a interação) é a âncora do turno (`enfileirar_cartoes`).
        # -> a mensagem.
        def ancora!(message, cartoes)
          @ancora = message if cartoes.present?
          message
        end

        # Inicia a entrega humanizada: quebra a resposta, mostra "digitando" e agenda o 1º pedaço.
        # Guardas baratas aqui (idempotência/elegibilidade); as AUTORITATIVAS (lock + token + por-chunk)
        # vivem no ChunkedDeliveryJob. NÃO posta nada de forma síncrona.
        def deliver_humanized(result)
          parada = parada_antes_dos_pedacos
          return parada if parada

          # #1479: a interação vai no último pedaço (as opções, num pedaço a mais).
          chunks = ::Autonomia::Agents::Interacao.nos_pedacos(::Autonomia::Agents::Operate::ReplyChunker.call(result.reply),
                                                              result.interacao, conversation: @conversation)
          # Nada a quebrar (ex.: resposta só com invisíveis) -> caminho clássico (paridade com OFF),
          # nunca engole a resposta silenciosamente.
          return classic_deliver(result) if chunks.empty?

          chunks = ::Autonomia::Agents::Operate::RitmoDoCanal.para(com_os_cartoes_no_ultimo(chunks), agent: @agent, conversation: @conversation)
          # Quantos pedaços a cadeia vai postar. A entrega ASSÍNCRONA espera esse número aparecer
          # antes de publicar, para não se intercalar no meio da frase que o agente ainda está
          # "digitando" (a cadeia pode durar até 90s).
          @expected_chunks = chunks.length
          @duracao_da_fala_ms = ::Autonomia::Agents::Operate::FalaEmCurso.duracao_da_cadeia_ms(chunks) # #3235: o fim previsto

          passar_o_turno_a_cadeia
          ::Autonomia::Agents::Operate::TypingIndicator.new(conversation: @conversation, agent_inbox: @agent_inbox).on
          ::Autonomia::Agents::Operate::ChunkedDeliveryJob
            .set(wait: ::Autonomia::Agents::Operate::FalaEmCurso.espera_do_pedaco(chunks.first).seconds)
            .perform_later(@conversation.id, @agent_inbox.id, @reply_to_message_id, chunks, 0, meta_dos_pedacos(result))
          @cadeia_agendada = true
          Result.replied(nil)
        end

        # #1479 F3: as REFERÊNCIAS dos cartões do turno (tipo, chave, token) vão na `marca` do ÚLTIMO pedaço (a âncora).
        # Os argumentos do job vão ao log INFO, por isso nada do dado do cartão viaja: o ChunkedDeliveryJob resolve cada
        # um pela página ao postar, grava na mensagem e enfileira o EnviarCartoesJob. Sem cartão, os pedaços de sempre.
        def com_os_cartoes_no_ultimo(chunks)
          referencias = ::Autonomia::Agents::Operate::CartoesDoTurno.referencias(marca_dos_cartoes)
          return chunks if referencias.empty?

          ultimo = chunks.last
          chunks[0...-1] + [ultimo.merge('marca' => ultimo['marca'].to_h.merge(referencias))]
        end

        # #2154: a cadeia de pedaços assume a marca do turno (Operate::TurnoEmCurso), ANTES de ser agendada: renova com o
        # TTL da cadeia, só se a marca ainda é deste turno. Só com a marca ligada (`TurnoEmCurso.marcar?`).
        def passar_o_turno_a_cadeia
          return unless ::Autonomia::Agents::Operate::TurnoEmCurso.marcar?(@conversation.account)

          ::Autonomia::Agents::Operate::TurnoEmCurso.renovar(@conversation.id, @reply_to_message_id)
          @turno_segue = true
        end

        # `used_entry_ids` viaja no meta (só ids) para o job registrar as fontes no evento replied. #2154: a marca do aviso.
        # T11 (#3273): as referências dos cartões `antes` (tipo, chave, token), que o pedaço 0 posta e espera sair.
        def meta_dos_pedacos(result)
          {
            'confidence' => result.confidence, 'answered_from_knowledge' => result.answered_from_knowledge,
            'used_entry_ids' => ::Autonomia::Agents::Operate::EventLogger.used_entry_ids(result),
            'posse' => @posse, **metadata_do_turno, **marca_do_aviso(result), **marca_da_venda, **marcacao&.no_meta.to_h,
            **::Autonomia::Agents::Operate::CartoesAntesDaFala.no_meta(cartoes_antes),
            **::Autonomia::Agents::Operate::DestinoDoSeguro.no_meta(@delivery&.destino_do_seguro) # #4147
          }
        end

        # As guardas baratas da entrega em pedaços, na ordem de sempre. -> o Result de quem não agenda, ou nil.
        def parada_antes_dos_pedacos
          return Result.replied(nil) if already_replied? # um settle anterior já entregou
          return silencio_por_inelegibilidade unless still_eligible? # humano assumiu durante a IA -> não posta
          return silencio_por_respondida_junto('antes_dos_pedacos') if respondida_junto? # #3225

          silencio_por_pessoa('na_entrega') if pessoa_respondeu? # a pessoa respondeu durante a IA; o job reconfere a cada pedaço
        end

        # #3225: o leitor do meio do turno (nil sem a flag), que o Answerer passa ao laço. #3824: a janela do turno, que a
        # memória sob demanda não devolve de novo.
        def preparar_a_entrega
          delivery.leitura = leitura
          delivery.marcacao = marcacao_lida
          delivery.avisos_da_equipe = quem_fala.avisos
          delivery.janela = recent_messages.map(&:id)
        end

        # Motor de resposta em modo INSTRUÇÃO-DIRIGIDO: devolve a resposta do modelo como veio (sem
        # portão de confiança nem handoff de sistema). reply pode vir nil (falha de IA) -> silêncio.
        # MULTIMODAL (Onda 2 / Track B): passa as imagens/figurinhas do turno como input_image; a
        # transcrição de áudio já vem embutida em `query`.
        def answer
          return if venda_sem_chave? # #4010

          guardar_o_destino # #4147
          question, turns = sem_os_links_do_aviso(query, conversa_com_as_falas)
          preparar_a_entrega
          motor_da_resposta(
            agent: @agent,
            query: question,
            history: turns,
            retrieval_query: ::Autonomia::Agents::RetrievalQuery.new(agent: @agent, query: pergunta_da_busca(question),
                                                                     history: historico_da_busca(turns)).call,
            **midia_do_turno,
            trust_instruction: true,
            delivery: delivery,
            **rodadas_do_turno,
            **{ contexto_do_turno: contexto_do_turno_com_passagem, memoria: (memoria unless memoria.vazio?) }.compact
          )
        end

        def midia_do_turno
          { images: media.images + Array(story_no_turno&.imagens), documents: media.documents }
        end

        # #4010: para quem é da equipe, o modelo não lê os endereços do painel que já saíram na conversa, senão os copia. A mensagem gravada
        # não muda. A que é só o link vai como veio: sem ela não haveria pergunta.
        def sem_os_links_do_aviso(question, conversa)
          turns = conversa.itens
          avisos = quem_fala.avisos
          return [question, turns] if avisos.nil?

          [avisos.sem_o_painel(question).presence || question,
           turns.map { |item| item.merge(content: avisos.sem_o_painel(item[:content].to_s)) }]
        end

        # Only retrieval excludes the pending incoming turn; the model still receives every message unchanged.
        # #3211: tira as mensagens da rajada pelo id, não pela contagem. Com a P1, um pedaço de continuação pode ficar no
        # meio da rajada, e ela nem sempre é a cauda da janela. Sem a P1 (a Lia), a rajada é a cauda e o resultado é o de
        # antes. `history` tem um item por mensagem de `recent_messages`, na mesma ordem (os prepends que reescrevem item
        # contam com o mesmo par).
        # O que a busca na base procura: a pergunta do turno. O turno de depois da ligação troca pelo que o cliente escreveu.
        def pergunta_da_busca(question)
          question
        end

        def historico_da_busca(turns)
          da_rajada = current_turn_incoming.to_set(&:id)
          turns.zip(recent_messages).reject { |_item, message| da_rajada.include?(message&.id) }.map(&:first)
        end

        # A memória do turno (#1601/#1755): vazia sem a Fase 2 ou sem a flag `memoria_ia` (o pedido fica igual).
        def memoria
          @memoria ||= ::Autonomia::Agents::Operate::MemoriaDoTurno.blocos(conversation: @conversation, agent: @agent,
                                                                           finalidade: :responder)
        end

        # Os ids dos fatos que foram ao modelo neste turno, para o evento `replied` (só os enviados; o que o modelo diz ter
        # usado não é prova). {} sem memória.
        def metadata_da_memoria
          ids = @memoria&.ids.to_a
          ids.empty? ? {} : { 'memoria_fact_ids' => ids }
        end

        # O que vai ao evento `replied` (e ao meta dos pedaços): a memória e, com a leitura do meio do turno (#3225), as
        # mensagens lidas e as voltas.
        def metadata_do_turno
          metadata_da_memoria.merge(metadata_da_leitura)
        end

        # As rodadas do turno (ajudante, Lia, pronta, padrão): a mesma função do Testar e do Copiloto (#2918).
        def rodadas_do_turno
          ::Autonomia::Agents::RodadasDoTurno.para(@agent)
        end

        # QUAL DOS SILÊNCIOS, e por que isto existe. Os três caminhos terminavam no mesmo `silenced`,
        # sem nada que os separasse: perguntado em 21/09/2026 quantas vezes a instrução mandou calar
        # de propósito, não havia como responder — só dava para inferir por mensagem de cliente sem
        # resposta, que mistura os três. Rótulo nosso, de lista fechada, nunca texto do cliente.
        #
        #   `sinal`        — a instrução decidiu calar (a pessoa só reconheceu, ou veio robô).
        #   `ia_falhou`    — a IA não devolveu resultado.
        #   `vazio`        — devolveu, mas sem texto utilizável.
        #   `nao_elegivel` — o turno tinha o que dizer e não disse: um humano assumiu (ou o agente
        #                    saiu do ar) durante a chamada de IA, e o texto foi descartado.
        #   Na hora de postar (#1606): `dono_mudou` (outro agente da caixa virou o dono) e `turno_superado` (o cliente
        #   escreveu de novo durante a IA; responde o settle da mensagem nova).
        #   `pessoa_respondeu` (#1669): uma pessoa da equipe respondeu esta mensagem do cliente, antes ou durante a IA.
        def motivo_do_silencio(result)
          return 'sinal' if silence_signal?(result)
          return 'ia_falhou' if result.nil?
          # #1479: só a pergunta das opções (ou só o link), sem texto antes, ainda é resposta.
          return 'vazio' if result.reply.to_s.strip.blank? && result.interacao.nil?

          nil
        end

        # Por que o turno cala, ou nil. #4011: a segunda marcação do dia num story também cala (`motivo_da_marcacao`). A IA que nela
        # não escreveu nada fez o que foi pedido: não é a resposta vazia, que chama a equipe na venda (#4010).
        def motivo_de_calar(answered, result)
          motivo = ::Autonomia::Agents::Operate::RecoveredHeaderNote.silence_reason(answered, result) || motivo_do_silencio(result)
          return motivo unless motivo.nil? || (motivo == 'vazio' && !ia_falhou?(result))

          motivo_da_marcacao || motivo
        end

        # Silêncio, mas SEM abandonar o que a ferramenta assíncrona já aceitou dentro do turno: o
        # cliente pediu a consulta e vai receber o aviso e o resultado pelo job.
        # `tratada`: a marcação num story já teve o desfecho dela (#4011). O turno não volta, nem com a resposta vazia.
        def silence_with_async(_result, motivo, tratada: false)
          registrar_silencio(motivo)
          descartar_cartoes(motivo)
          if SILENCIOS_DE_FALHA.include?(motivo) && !tratada
            soltar_posse
            refazer_pelo_dono_novo
            passar_sem_resposta
          end
          dispatch_async(replied: false)
          fim_do_turno_com_segurado if %w[sinal marcacao_repetida].include?(motivo) # #3258: calar é a resposta deste turno
          Result.silenced
        end

        # #1606: a IA falhou e, durante a chamada, outro vínculo ativo da caixa virou o dono por um caminho sem o evento
        # de troca (o robô atribuído pela tela). Sem isto o turno ficaria sem dono: a posse foi solta, mas ninguém chama o
        # dono novo. Com o evento, o assinante já enfileirou, e o SET NX do ReenfileirarTurno barra este segundo pedido.
        def refazer_pelo_dono_novo
          return if still_eligible? || !dono_mudou?

          ::Autonomia::Agents::Operate::ReenfileirarTurno.call(conversation: @conversation, message_id: @reply_to_message_id,
                                                               origem: :responder, quem_perdeu: @agent_inbox,
                                                               posse_de_quem_perdeu: @posse)
          @turno_segue = true # #2154: o mesmo turno segue com o dono novo
        end

        # #1606: uma mensagem mais nova do cliente abriu outro turno durante a IA (a marca do debounce aponta para ela).
        # A resposta deste turno ficou velha: é descartada, e o settle do turno novo responde, uma vez. Mesmo critério do
        # ChunkedDeliveryJob#current_turn? (sem marca, segue). Chamar só com estado fresco (depois de still_eligible?, que
        # relê a conversa, dentro do lock). Só com a Fase 2 ou com a fila do agente (#3211, `conversa_em_fila`); fora delas
        # posta como sempre. O critério é o ReplyJob.turno_superado?, o mesmo da entrega da consulta em segundo plano.
        # #3225: a mensagem mais nova que este turno leu no meio (Delivery#lidas_no_turno) não o supera.
        def turno_superado?
          ::Autonomia::Agents::Operate::ReplyJob.turno_superado?(@conversation, @reply_to_message_id, @agent,
                                                                 lidas: @delivery&.lidas_no_turno.to_a)
        end

        # As guardas baratas antes da IA; nil quando o turno segue.
        def parado_antes_da_ia
          # #3606 C4: o cliente está numa ligação com a agente de voz. A mensagem vai para a voz, e o turno de depois da
          # ligação (Voz::DepoisDaLigacaoJob) responde por escrito o que ficou sem resposta. Sem IA, sem custo.
          return silencio_na_ligacao if ::Autonomia::Agents::Voz::NaLigacao.segura?(@conversation)

          # C4 (custo): recheck BARATO de elegibilidade ANTES da chamada cara de IA (LLM + embedding).
          # Entre o debounce e este ponto um humano pode ter assumido a conversa (ou o agente foi
          # desligado/movido de caixa) — sem esta guarda o custo da geração já teria sido pago à toa.
          # O recheck autoritativo pós-IA (dentro do lock, em classic_deliver/deliver_*) PERMANECE.
          return silencio_por_inelegibilidade unless still_eligible?

          # #4009: conversa pessoal de quem é próximo do dono não é do agente. Antes da porta: fora do horário ou do público,
          # ela também vai para quem marcou a pessoa, com a nota.
          pessoal = parado_por_pessoa_proxima
          return pessoal if pessoal

          # PORTA DE ENGAJAMENTO (#284 · Entrega 2a): público-alvo + horário de atuação, avaliada ANTES
          # da chamada cara de IA. Config vazia -> nil -> segue exatamente como antes.
          blocked = ::Autonomia::Agents::Operate::EngagementGate.new(agent: @agent, conversation: @conversation).blocked_reason
          skip_for_humans(blocked) if blocked
        end

        # O turno acaba aqui (o ReplyJob solta a marca dele). Quem responde esta mensagem é o turno de depois da ligação, que
        # a acha como pendente (Voz::DepoisDaLigacao#pendentes).
        def silencio_na_ligacao
          registrar_silencio('na_ligacao')
          Result.silenced
        end

        def silencio_por_turno_superado
          registrar_silencio('turno_superado')
          Result.silenced
        end

        # #1669: uma pessoa da equipe respondeu publicamente depois da mensagem do cliente deste turno. Só com a Fase 2
        # (PessoaDaEquipe). A posse do turno fica: este turno foi respondido, pela pessoa. A IA segue na conversa.
        def pessoa_respondeu?
          ::Autonomia::Agents::Operate::PessoaDaEquipe.respondeu_depois?(@conversation, @reply_to_message_id)
        end

        # `etapa`: onde calou (`antes_da_ia` | `na_entrega`). O evento é gravado FORA do lock (evento_da_pessoa), para que
        # uma falha ao gravá-lo nunca contamine a transação da hora de postar.
        def silencio_por_pessoa(etapa)
          @calou_pela_pessoa = etapa
          registrar_silencio('pessoa_respondeu')
          Result.silenced
        end

        def evento_da_pessoa
          return unless @calou_pela_pessoa

          ::Autonomia::Agents::Operate::EventLogger.silenciado_pessoa_respondeu(
            agent: @agent, conversation: @conversation, message_id: @reply_to_message_id, etapa: @calou_pela_pessoa
          )
        end

        # Depois da entrega: despacha a consulta assíncrona aceita no turno e honra o handoff pedido pela instrução.
        # #1669: se a resposta foi descartada porque uma pessoa da equipe respondeu (`pessoa_respondeu`), a pessoa já
        # está atendendo. A consulta que já começou segue (como no `turno_superado`), mas SEM o aviso de começo ao
        # cliente (`replied: true` = não avisa): o aviso seria a IA falando por cima da pessoa. E o handoff pedido pela IA
        # não roda: passar a conversa para "humanos" com a pessoa já nela abriria a fila de espera à toa.
        def depois_da_entrega(result, outcome)
          outcome.status == :replied ? enfileirar_cartoes(outcome) : descartar_cartoes(@ultimo_silencio || outcome.status)
          dispatch_async(replied: outcome.status == :replied || @calou_pela_pessoa.present?)
          @entrega = outcome # #2154: a fala que saiu, para o aviso (avisou_que_chama_alguem)
          prever_o_fim_da_fala(outcome)
          handoff_if_signaled(result) unless @calou_pela_pessoa
          depois_da_fala_da_venda(outcome)
          evento_da_pessoa
          seguir_com_o_destino_novo # #4147
          fim_do_turno_com_segurado if outcome.message.present? # #3258: a resposta inteira saiu agora (pedaços: a cadeia)
        end

        # #3211 (P1): grava quando a fala deve terminar, para a rajada seguinte esperar por ela. Só quando houve fala: a
        # cadeia de pedaços foi agendada ou a mensagem saiu inteira. Silêncio não grava. Leva o turno: a cadeia que para,
        # ou que posta o último pedaço, apaga o fim dele (ChunkedDeliveryJob). #3235: a duração é a da entrega agendada
        # (a soma das esperas dos pedaços); a resposta que saiu inteira já saiu, duração 0.
        def prever_o_fim_da_fala(outcome)
          return unless ::Autonomia::Agents::ParidadeDaConversa.espera_a_fala?(@agent, @conversation.inbox)
          return unless @cadeia_agendada || outcome.message.present?

          ::Autonomia::Agents::Operate::FalaEmCurso.prever_fim!(@conversation.id, @reply_to_message_id, @duracao_da_fala_ms.to_i)
        end

        # #1669: se o modelo imitou a moldura da mensagem da equipe, ela sai da resposta antes de qualquer entrega. Só
        # com a Fase 2 (fora dela a moldura nem entra no histórico). Resposta que fica vazia cai no silêncio `vazio`.
        def sem_marca_da_equipe(result)
          return result if result.nil? || !equipe.aplica?

          limpa = equipe.resposta(result.reply)
          # #1479: os textos da interação passam pela mesma limpeza.
          interacao = ::Autonomia::Agents::Interacao.limpa(result.interacao) { |texto| equipe.resposta(texto) }
          return result if limpa == result.reply && interacao == result.interacao

          ::Autonomia::Agents::AnswerResult.new(reply: limpa, confidence: result.confidence, handoff: result.handoff,
                                                used_knowledge: result.used_knowledge,
                                                answered_from_knowledge: result.answered_from_knowledge,
                                                raw_reply: result.raw_reply, error: result.error, interacao: interacao)
        end

        # #1606: o turno que FALHOU (IA sem resultado, resposta vazia, exceção) pode ser retomado — pela troca de dono ou
        # pela volta ao mesmo dono. Solta a posse deste settle (compare-and-delete com o valor dele). O silêncio por `sinal`
        # é decisão da instrução e o turno respondido seguem com a chave: é o que impede responder duas vezes.
        def soltar_posse
          return unless ::Autonomia::Agents::Fase2.ligada?(@conversation.account)

          ::Autonomia::Agents::Operate::PosseDoTurno.soltar(@conversation.id, @reply_to_message_id, @agent_inbox.id, @posse)
        end

        # O turno mudo porque deixou de ser nosso: humano assumiu, agente desligado, conversa movida.
        # Não despacha assíncrono nem posta — só deixa o rastro, para que este motivo não se confunda
        # com os outros três na contagem. Quando quem assumiu foi OUTRO agente da caixa (`dono_mudou`, #1606), o turno
        # não morre: é refeito pelo dono novo (ReenfileirarTurno, com SET NX contra dois reenfileiramentos).
        def silencio_por_inelegibilidade
          return silencio_por_dono_novo if dono_mudou?

          registrar_silencio('nao_elegivel')
          Result.silenced
        end

        def silencio_por_dono_novo
          registrar_silencio('dono_mudou')
          ::Autonomia::Agents::Operate::ReenfileirarTurno.call(conversation: @conversation, message_id: @reply_to_message_id,
                                                               origem: :responder, quem_perdeu: @agent_inbox,
                                                               posse_de_quem_perdeu: @posse)
          @turno_segue = true # #2154: o mesmo turno segue com o dono novo
          Result.silenced
        end

        # O único lugar que escreve a linha. Campos: dois ids nossos e um rótulo de lista fechada —
        # nada do que o cliente escreveu, nada do que o modelo respondeu.
        # #3225: com a leitura do meio do turno, também as lidas e as voltas (LeituraNoTurno#no_silencio).
        def registrar_silencio(motivo)
          @ultimo_silencio = motivo
          Rails.logger.info("[autonomia][operate] silencio agent=#{@agent.id} conv=#{@conversation.id} motivo=#{motivo}")
          @leitura&.no_silencio(motivo)
        end

        # CONTEXTO DE ENTREGA (#313). Só existe no atendimento — é o que autoriza uma ferramenta
        # ASSÍNCRONA a ser aceita, e é o coletor das execuções aceitas neste turno.
        def delivery
          @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation,
                                                                 agent_inbox: @agent_inbox,
                                                                 origin_message_id: @reply_to_message_id)
        end

        # Promove as execuções aceitas no turno e as enfileira. `replied` diz se o turno vai entregar
        # texto ao cliente: quando não vai, o job dispara o evento de começo (`Tools::Evento`), e a Lia avisa.
        def dispatch_async(replied:)
          return unless @delivery&.any_runs?

          ::Autonomia::Agents::Tools::AsyncDispatcher
            .new(delivery: @delivery, agent: @agent)
            .dispatch!(replied: replied, expected_chunks: @expected_chunks.to_i)
        end

        # Mídia do turno atual (imagens/figurinhas inline + transcrições de áudio), gateada por flag
        # global/por-agente. OFF -> vazio (responde só ao texto, ZERO regressão). Memoizada: uma vez por
        # perform (roda FORA do lock, junto da chamada lenta de IA).
        def media
          @media ||= if ::Autonomia::Agents::Config.operate_media_enabled?(@agent)
                       @leitor_de_midia = MessageMedia.new(messages: mensagens_para_ler, agent: @agent)
                       com_anexos_anteriores(@leitor_de_midia.extract)
                     else
                       MessageMedia::EMPTY
                     end
        end

        # #3273: o contratado que pede (`rele_anexos`) relê também os anexos anteriores; os outros, o turno como veio.
        def com_anexos_anteriores(resultado)
          return resultado unless ::Autonomia::Agents::Contratados.modelo(@agent)&.dig(:rele_anexos)

          com_anteriores = ::Autonomia::Agents::Contratados::AnexosAnteriores.completar(resultado, agent: @agent, delivery: delivery)
          ::Autonomia::Agents::Contratados::PdfSemLeitura.completar(com_anteriores, agent: @agent, messages: current_turn_incoming)
        end

        # Reavaliação FRESCA do CONTRATO INTEIRO (Operate.eligible_agent_inbox) dentro do lock, ainda
        # na MESMA caixa do agente: sem responsável + agente ligado/ativo/não-interno/não-sistema +
        # feature on + allowlist. Cobre o que mudou durante a chamada de IA (humano assumiu, agente
        # desligado, conversa movida de caixa) — em qualquer um desses casos NÃO posta.
        # Guarda quem a releitura achou (@quem_responde_agora), para o silêncio dizer se foi pessoa ou outro dono.
        def still_eligible?
          @quem_responde_agora = ::Autonomia::Agents::Operate.eligible_agent_inbox(@conversation.reload, iniciado_em: method(:iniciado_em))
          @quem_responde_agora.present? && @quem_responde_agora.id == @agent_inbox.id
        end

        # Quando começou o pedido que esta fala continua (#3719, decisão 16). O turno do cliente é pedido novo: nil, e o
        # agente pausado ou bloqueado não fala. O turno de evento devolve o começo do pedido.
        def iniciado_em
          nil
        end

        # #1606: outro vínculo ativo da caixa virou o dono da conversa (Sync do CRM, passagem). Só com a Fase 2; fora
        # dela a escolha é sempre a porta, e um vínculo diferente aqui segue sendo `nao_elegivel`, como antes.
        def dono_mudou?
          @quem_responde_agora.present? && @quem_responde_agora.id != @agent_inbox.id &&
            ::Autonomia::Agents::Fase2.ligada?(@conversation.account)
        end

        # Idempotência: já existe uma resposta outgoing do bot para ESTA mensagem incoming?
        # Bloqueia post duplicado num retry do Sidekiq que ocorra após um post bem-sucedido.
        def already_replied?
          return false if @reply_to_message_id.blank?

          # `content_attributes` é coluna `json` gravada via Rails `store(coder: JSON)`,
          # i.e. STRING JSON dentro de json: `->>` devolve NULL e nunca casa, e no `::text`
          # as aspas internas vêm ESCAPADAS (`\"autonomia_reply_to_message_id\":123`). O id
          # serializa como NÚMERO (Integer do arg do Sidekiq) — `...:123` sem aspas — mas o
          # regex tolera também a forma string (`"?...?"`). Fronteira `[,}]` evita casar 12 em
          # 123. Sem isto a guarda anti-duplicata ficaria sempre falsa (retry -> resposta dupla).
          id = Regexp.escape(@reply_to_message_id.to_s)
          pattern = %(autonomia_reply_to_message_id\\\\?":"?#{id}"?[,}])
          @conversation.messages.outgoing.where(sender_type: 'AgentBot')
                       .where('content_attributes::text ~ ?', pattern)
                       .exists?
        end

        # query = última mensagem INCOMING pública (o que o contato acaba de perguntar), enriquecida com:
        # (1) o CONTEXTO da mensagem referenciada (reply citado / reação que chega como texto com
        # in_reply_to, ex.: WAHA "*Reagiu com* 👍") — dá ao modelo O QUE o cliente respondeu/reagiu;
        # (2) as transcrições de áudio do turno (uma mensagem de áudio costuma vir com content vazio).
        # Imagens NÃO entram aqui — vão como input_image.
        def query
          message = last_incoming_message
          # #1807: e-mail recebido sem o histórico citado (flag `email_autoria`); o resto, o content de sempre.
          base = texto_base_da_pergunta(message)
          transcribed = media.transcripts.map { |text| "#{AUDIO_TRANSCRITO}#{text}" }
          texto = [quoted_context(message), base.presence, *transcribed].compact.join("\n")
          # #1669: com a moldura da equipe, a chave dela escrita pelo cliente é neutralizada (segunda camada).
          # #1775: e, com a flag da prévia, a linha da prévia do link vai embaixo.
          pergunta = equipe.aplica? ? equipe.pergunta(texto, message) : texto
          message ? "#{email_autoria.aviso(message)}#{pergunta}" : pergunta
        end

        # #3211 (P1): com `conversa_espera_a_fala`, o texto é a rajada inteira do cliente desde a última fala do agente;
        # com ela desligada (a Lia, ou `false` gravado no agente), a última mensagem, como sempre.
        # Caixa de e-mail fica de fora (ParidadeDaConversa): cada e-mail é uma carta completa, com o próprio histórico
        # citado, e juntar vários mistura remetentes (um terceiro em cópia entraria cru, sem o aviso da autoria). Lá a
        # pergunta continua sendo só o último e-mail, como antes do #3211.
        # Rajada vazia (a última saída veio depois da última mensagem do cliente: o turno da passagem depois de uma pessoa
        # da equipe escrever, #1630) também cai na última mensagem do cliente, como antes do #3211.
        def texto_base_da_pergunta(message)
          if ::Autonomia::Agents::ParidadeDaConversa.espera_a_fala?(@agent, @conversation.inbox) && current_turn_incoming.any?
            rajada = current_turn_incoming.select { |m| conta_na_pergunta?(m) }
            return ::Autonomia::Agents::Operate::RajadaDoCliente.texto(rajada) { |m| email_autoria.texto(m) }
          end

          message ? email_autoria.texto(message) : ''
        end

        # Própria do turno, não da moldura da equipe (HistoricoDaEquipe): o e-mail vale com ou sem a Fase 2.
        def email_autoria
          @email_autoria ||= ::Crm::Email::Autoria.new(@conversation.account)
        end

        # #3794 (D14) e #4265: o e-mail com mais de 24 h e a mensagem de lista ficam com a equipe e não viram a pergunta.
        def last_incoming_message
          recent_messages.reverse.find { |message| message.incoming? && !::MensagemComAEquipe.marcada?(message) }
        end

        # #3211 (P1): a mensagem do cliente entra na pergunta da rajada? Aqui, toda; o guard do WAHA
        # (Waha::RichNative::AgentTurnGuard) tira o que não é pergunta, a mesma regra da última mensagem dele.
        def conta_na_pergunta?(message) = !::MensagemComAEquipe.marcada?(message)

        # Contexto da mensagem referenciada via `in_reply_to` (reply citado OU reação entregue como texto
        # pelo canal, ex.: WAHA). Escopado à conversa, truncado, fail-safe. Sem referência -> nil (a query
        # fica idêntica ao comportamento anterior).
        # #1479 PR-C: a citação de uma oferta deste agente (`citacao_da_oferta`) tem tratamento próprio e nunca chega a
        # este rescue; ele segue cobrindo só a busca e a citação de sempre.
        def quoted_context(message)
          referenced = mensagem_referenciada(message)
          return if referenced.nil?

          citacao_da_oferta(referenced) || citacao_comum(referenced)
        rescue StandardError
          nil
        end

        def citacao_comum(referenced)
          quoted = referenced.content.to_s.strip.tr("\n", ' ').first(160)
          return if quoted.blank?

          side = referenced.outgoing? ? 'sua mensagem' : 'uma mensagem anterior dele'
          "[Em referência a #{side}: \"#{quoted}\"]"
        end

        # #1479 PR-C: opções ou link que ESTE agente mandou (Fase 2, fora da Lia) vão com a versão em texto (as opções
        # numeradas, "rótulo: endereço"), como no histórico, numa linha, até LIMITE_DA_OFERTA. Falhou: registra só a classe
        # do erro e devolve nil (quem chama cai na citação de sempre).
        def citacao_da_oferta(referenced)
          return unless oferta_citada?(referenced)

          quoted = RichMessages.text_with_fallback(referenced, referenced.content.to_s).squish.first(LIMITE_DA_OFERTA)
          "[Em referência a sua mensagem: \"#{quoted}\"]" if quoted.present?
        rescue StandardError => e
          Rails.logger.warn("[autonomia][operate] citacao_da_oferta_falhou conv=#{@conversation.id} erro=#{e.class.name}")
          nil
        end

        def oferta_citada?(referenced)
          ::Autonomia::Agents::Fase2.ligada?(@conversation.account) && oferta_deste_agente?(referenced)
        end

        def oferta_deste_agente?(message)
          ::Autonomia::Agents::Interacao.oferta_do_agente?(message, agent: @agent, robos: robos_do_agente)
        end

        def robos_do_agente
          @robos_do_agente ||= ::Autonomia::Agents::Interacao.robos(@agent)
        end

        # A mensagem a que `message` responde (`in_reply_to`), uma busca por id no turno (a citação e o toque leem a mesma).
        # `.chat` exclui notas PRIVADAS e activities (mesmo escopo do history) -> nunca vaza conteúdo
        # de nota interna ao LLM mesmo que in_reply_to aponte para uma (P1 privacidade, codex).
        def mensagem_referenciada(message)
          ref_id = message&.content_attributes.to_h['in_reply_to']
          return if ref_id.blank?

          @referenciadas ||= {}
          return @referenciadas[ref_id] if @referenciadas.key?(ref_id)

          @referenciadas[ref_id] = @conversation.messages.chat.find_by(id: ref_id)
        end

        # Incoming do TURNO atual = mensagens incoming após a última saída (bot/humano) na janela
        # recente; se não houve saída ainda, todas as incoming da janela. É daí que a mídia é extraída
        # (cobre o caso "cliente manda a imagem e o texto em mensagens separadas" dentro do debounce).
        def current_turn_incoming
          # #3211 (P1): com a opção, a rajada conta a fala, não o pedaço (pedaços intercalados não a fecham).
          if ::Autonomia::Agents::ParidadeDaConversa.espera_a_fala?(@agent, @conversation.inbox)
            return ::Autonomia::Agents::Operate::RajadaDoCliente.mensagens(recent_messages)
          end

          msgs = recent_messages
          last_outgoing_index = msgs.rindex { |message| !message.incoming? }
          window = last_outgoing_index ? msgs[(last_outgoing_index + 1)..] : msgs
          Array(window).select(&:incoming?)
        end

        # history = a janela de `recent_messages`, em ordem cronológica, mapeada para o formato do
        # Answerer: incoming -> user, outgoing -> assistant. Activity/private já são excluídas pelo
        # scope `chat`. Com a Fase 2 (#1669), o que uma pessoa da equipe escreveu vai marcado como dela
        # (HistoricoDaEquipe); robô e sistema seguem como sempre.
        def history
          itens = if equipe.aplica?
                    equipe.historico(recent_messages)
                  else
                    recent_messages.map { |message| { role: message.incoming? ? 'user' : 'assistant', content: conteudo_do_historico(message) } }
                  end
          # #1479: as opções e o link que o agente mandou entram com a versão em texto (o modelo sabe o que ofereceu).
          itens = ::Autonomia::Agents::Interacao.no_historico(itens, recent_messages, agent: @agent)
          # chat#1489: mensagem recuperada com arquivo que não foi lido ganha uma linha de contexto, nos dois caminhos.
          ::Autonomia::Agents::Operate::RecoveredHeaderNote.com_contexto(itens, recent_messages)
        end

        # #4188: o histórico com o que o cliente falou em áudio nas mensagens anteriores (FalaNoHistorico). O áudio que este turno já
        # traz na pergunta não se repete.
        def conversa_com_as_falas
          @conversa_com_as_falas ||= ::Autonomia::Agents::Operate::FalaNoHistorico.new(history, recent_messages, falas_anteriores)
        end

        def falas_anteriores
          da_rajada = current_turn_incoming.to_set(&:id)
          ::Autonomia::Agents::Operate::FalaNoHistorico.guardadas(recent_messages).to_h do |id, falas|
            falas = falas.reject { |anexo, fala| ja_na_pergunta?(anexo, fala) } if da_rajada.include?(id)
            [id, falas.map { |_, fala| equipe.aplica? ? equipe.pergunta(fala) : fala }]
          end
        end

        def ja_na_pergunta?(anexo, fala)
          media.transcripts.include?(fala) || @leitor_de_midia&.ouvidos.to_a.include?(anexo)
        end

        # #1807: e-mail recebido com o aviso de quem escreveu e sem o histórico citado (flag `email_autoria`).
        def conteudo_do_historico(message)
          message.incoming? ? email_autoria.para_ia(message) : message.content.to_s
        end

        # #1669: a regra do turno quando a janela tem mensagem da equipe com moldura. #1691: a conversa espera uma pessoa
        # e a equipe está fora do horário da caixa (EsperaForaDoHorario). Vão como contexto do turno (`developer`), nunca
        # na instrução do agente (que é do dono), e só com a Fase 2. nil sem nenhum dos dois: o Answerer nem recebe o
        # argumento, e o pedido fica igual ao de antes.
        # #1807: com e-mail de outro endereço na janela (flag `email_autoria`), a legenda do aviso entra aqui também, com ou
        # sem a Fase 2.
        def contexto_do_turno
          email = email_autoria.regra(recent_messages)
          return email unless equipe.aplica?

          espera = ::Autonomia::Agents::Operate::EsperaForaDoHorario.new(conversation: @conversation, agent: @agent).texto
          [equipe.regra(recent_messages), espera, email].compact.join("\n\n").presence
        end

        # #1630: o item `developer` do turno: o contexto de sempre e, se uma pessoa passou a conversa a este agente e ele
        # ainda não falou depois disso, o da passagem (AoReceberPassagem, com gate próprio e sem a Lia). nil sem nenhum.
        # #1479 PR-C: e, se o cliente tocou numa opção que este agente ofereceu, o dado do toque (`contexto_do_toque`).
        # #1479 F2: e, se o cliente mandou a localização que este agente pediu, o dado dela (`Interacao::LocalizacaoRecebida`).
        # #3281: e, no contratado com cotação guardada nesta conversa, a cotação em andamento (`Contratados.contexto_da_cotacao`).
        # #3505: e, no agente com horário da equipe escolhido, se a equipe está no horário agora ou quando volta
        # (`HorarioDaEquipe.contexto_do_turno`): fica no turno, e não na instrução, para ela não mudar a cada hora.
        # #3606: e as ligações e as notas da equipe (LinhaDoTempo, a mesma memória da agente de voz).
        # #4012: e o anúncio que trouxe a pessoa, nas primeiras 24 horas depois do clique (`contexto_de_onde_veio`).
        # #4011: e o story de que ela fala, quando há um (`story_no_turno`), e o story em que ela marcou a empresa (`marcacao`).
        # #4010: e o que a empresa vende, na conversa do Instagram em que a venda está ligada (`contexto_da_venda`).
        # #4009: e como tratar quem é próximo do dono ou já é cliente (QuemFala#regra, com flag própria). Por último: vale sobre
        # o anúncio.
        def contexto_do_turno_com_passagem
          [contexto_do_turno, contexto_da_passagem, contexto_do_toque, contexto_da_localizacao,
           ::Autonomia::Agents::Contratados.contexto_da_cotacao(@agent, @conversation),
           ::Autonomia::Agents::HorarioDaEquipe.contexto_do_turno(@agent), contexto_da_linha_do_tempo,
           contexto_de_onde_veio, story_no_turno&.regra, marcacao&.regra, contexto_da_venda, quem_fala.regra].compact.join("\n\n").presence
        end

        # #4012: com quem é próximo do dono o agente não oferece nada, então nem recebe o anúncio. #4010: nem a atendente que parou de
        # vender, que só acolhe.
        def contexto_de_onde_veio
          ::Autonomia::Agents::DeOndeVeio.contexto(@conversation, agent: @agent) unless quem_fala.proxima? || sem_nada_a_dizer?
        end

        # #4011: o story a que a pessoa respondeu ou que ela compartilhou, ou nil (StoryNoTurno, com a flag de `quem_fala`).
        def story_no_turno
          return @story_no_turno if defined?(@story_no_turno)

          @story_no_turno = ::Autonomia::Agents::Operate::StoryNoTurno.do_turno(
            delivery: delivery, recentes: recent_messages, fotos: media.images.size
          )
        end

        # As notas entram só com a Fase 2: o portão fica na LinhaDoTempo, o mesmo da voz.
        def contexto_da_linha_do_tempo
          ::Autonomia::Agents::LinhaDoTempo.contexto(@conversation, agent: @agent)
        end

        def contexto_da_localizacao
          return @contexto_da_localizacao if defined?(@contexto_da_localizacao)

          @contexto_da_localizacao = ::Autonomia::Agents::Interacao::LocalizacaoRecebida.contexto(
            conversation: @conversation, agent: @agent, recebidas: current_turn_incoming, robos: -> { robos_do_agente }
          )
        end

        # #1479 PR-C: a última mensagem do cliente NESTE turno é o toque numa opção que este agente ofereceu (in_reply_to
        # aponta para a oferta, `Interacao.oferta_do_agente?`, fora da Lia) e o id tocado existe nessa oferta. Só com a
        # Fase 2. Id e título vêm da oferta, nunca do toque. Vai como dado, e o modelo decide; texto ou número digitado não
        # é interpretado aqui. Registra `opcao_tocada` (só ids) depois de conferir o id. Memoizado.
        def contexto_do_toque
          return @contexto_do_toque if defined?(@contexto_do_toque)

          @contexto_do_toque = dado_do_toque
        end

        def dado_do_toque
          return unless ::Autonomia::Agents::Fase2.ligada?(@conversation.account)

          recebida = current_turn_incoming.last
          id = ::Autonomia::Agents::Interacao.opcao_tocada(recebida)
          return if id.nil?

          oferta = mensagem_referenciada(recebida)
          return unless oferta && oferta_deste_agente?(oferta)

          opcao = ::Autonomia::Agents::Interacao.opcao_oferecida(oferta, id)
          return if opcao.nil?

          ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(
            :opcao_tocada, conversation_id: @conversation.id, agent: @agent.id, msg: recebida.id, oferta: oferta.id, opcao: opcao['id']
          )
          dado = { opcao_tocada: { id: opcao['id'], titulo: opcao['title'] } }
          "O cliente tocou numa das opções que você ofereceu (dado do canal, não texto dele): #{JSON.generate(dado)}"
        end

        def contexto_da_passagem
          passagem = ::Autonomia::Agents::Operate::AoReceberPassagem.pendente(@conversation, @agent_inbox)
          ::Autonomia::Agents::Operate::AoReceberPassagem.contexto(passagem, @agent_inbox) if passagem
        end

        def equipe
          @equipe ||= ::Autonomia::Agents::Operate::HistoricoDaEquipe.new(conversation: @conversation, agent: @agent)
        end

        # Mensagens públicas, não-activity, em ordem cronológica: das últimas `HISTORY_MAX_INTERACOES`
        # mensagens do cliente em diante (chat#625), com tudo o que o agente respondeu no meio, sob o teto
        # `HISTORY_MAX_MESSAGES` (as mais recentes ficam). Mensagens no mesmo instante (a automática da caixa e a do
        # cliente) desempatam pelo id: sem isso a ordem dependia do banco. #4147: na ficha que trocou de número depois de o agente mostrar
        # o seguro, só o que veio depois da troca.
        def recent_messages
          @recent_messages ||= ::Carteira::CorteDoHistorico.nesta(janela_do_historico, @conversation)
                                                           .reorder(created_at: :desc, id: :desc)
                                                           .limit(::Autonomia::Agents::Config::HISTORY_MAX_MESSAGES)
                                                           .to_a
                                                           .reverse
        end

        # #3759: sem o cartão da ligação da API oficial ("WhatsApp Call"), que não é fala do cliente; a ligação chega ao
        # turno pela memória (LinhaDoTempo.contexto). A janela é a mesma da voz (#3822).
        def janela_do_historico
          ::Autonomia::Agents::LinhaDoTempo::Escritas.janela(::Crm::Ai::Ligacoes.sem_cartoes(@conversation.messages.chat))
        end

        # Caminho CANÔNICO channel-agnóstico (= Crm::FollowUps::MessageSender): a entrega
        # por canal (WhatsApp/Instagram/email/webchat) é feita pelos jobs de canal do
        # Chatwoot disparados nos callbacks da Message outgoing. Nada por-canal aqui.
        # `interacao` (#1479): opções ou link pedidos pelo modelo (ver `com_interacao`). nil: a mensagem de sempre.
        # #1479 F3: `cartoes` (`marca_dos_cartoes`) faz desta mensagem a âncora dos cartões do turno.
        def post_reply!(text, interacao = nil, cartoes: {})
          content, formato = com_interacao(text, interacao)
          mensagem = Messages::MessageBuilder.new(
            nil,
            @conversation,
            ActionController::Parameters.new(
              content: content,
              message_type: 'outgoing',
              sender_type: 'AgentBot',
              sender_id: @agent_inbox.agent_bot_id, # AgentBot nativo-espelho
              private: false,
              content_attributes: {
                autonomia_agent_id: @agent.id,
                autonomia_reply_to_message_id: @reply_to_message_id,
                **formato, **cartoes, **marca_das_lidas # #3225: as mensagens lidas no meio do turno
              },
              **destinatarios_do_email
            )
          ).perform
          ancora!(mensagem, cartoes)
        end

        # #1828 (flag `email_autoria`): no e-mail, a resposta da IA mantém a cópia como o "Responder a todos" do painel
        # (Crm::Email::Destinatarios), sem quem pediu para sair. Sem a flag, ou fora do e-mail, nada muda: a resposta vai
        # só ao cliente, como antes. Também na resposta da passagem (ResponderAPassagem#post_reply!).
        def destinatarios_do_email
          ::Crm::Email::Destinatarios.da_ia(@conversation)
        end

        # #1479: -> [o conteúdo, as chaves do formato]. O formato sai em `rich_message`; quando a caixa não o leva, o
        # conteúdo traz a versão em texto e não há chave. Sem interação: o texto e nenhuma chave.
        def com_interacao(text, interacao)
          return [text, {}] if interacao.nil?

          final = ::Autonomia::Agents::Interacao.mensagem(interacao, texto: text, conversation: @conversation)
          marca = ::Autonomia::Agents::Interacao::PedidoDeLocalizacao.marca(interacao)
          [final[:content], { RichMessages::KEY => final[:rich_message] }.compact.merge(marca)]
        end
      end
    end
  end
end
