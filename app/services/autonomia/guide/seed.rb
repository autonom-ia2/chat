module Autonomia
  module Guide
    # Cria/garante o agente "Guia da Plataforma" de uma conta e ingere a base de conhecimento
    # (os fluxos de guia-produto.md) com chunking POR FLUXO (`ManualGravado`) para retrieval exato.
    #
    # GLOBAL / AUTO-ON: o Guia nasce sozinho em QUALQUER conta elegível (Autonomia habilitada =
    # ENV master + chave de IA do Kanban resolvível). Idempotente: chamado no boot do chat (lazy)
    # e re-semeia só quando a versão do KB embarcado muda (config['guide_kb_version']).
    #
    # O manual não segura o Guia (#4082, termo 1.6): até o novo ficar pronto, `ready_agent` devolve o Guia com o anterior, já
    # com a instrução e as ferramentas de agora. Sem manual nenhum, ele responde com a lista de explicações, a conta e a
    # internet. O painel aberto (`GuideConversasController#atual`) já põe o preparo na fila, antes da primeira pergunta.
    #
    # A base é NOSSA e GLOBAL (mesmo conteúdo em todas as contas), versionada pelo arquivo embarcado
    # na imagem. Só super-admin/engenharia atualiza (trocando o arquivo + nova versão).
    class Seed
      SYSTEM_KEY = 'platform_guide'.freeze
      KB_PATH = Rails.root.join('lib/operator_guide/guia-produto.md')
      INSTRUCTION_PATH = Rails.root.join('lib/operator_guide/guia-instrucao.md')
      LOCK_NS = 4_242 # namespace do advisory lock (1 guia por conta, anti-corrida no lazy seed)
      # A de criar é outra: quem pergunta enquanto o manual é preparado não espera por ele.
      LOCK_DE_CRIAR = 4243
      # Um preparo na fila por conta e versão. Cobre as novas tentativas do `EnsureJob`.
      ESPERA_DO_PREPARO = 10.minutes
      MANUAL_INCOMPLETO = 'incompleto'.freeze

      # As ferramentas que o Guia usa para ler a conta, mudar a conta com
      # desfazer (#855), propor o que não tem volta (#568), levar a pessoa até a
      # tela (#590), abrir uma explicação do manual (#4082), ler a Central de Ajuda (#617) e ler uma página da internet
      # (#857), consultar o formato de uma ação antes de montar o corpo (#900) e classificar muitos itens
      # de uma vez com o Jev (#858), responder com os números da tela Relatórios, revisar conversas em lote (#3158) e
      # reconectar o WhatsApp do QR Code (#4253).
      # Ficam no config canônico, então a cura reasserta: ninguém desliga
      # por acidente, e nenhum agente de conta as herda.
      FERRAMENTAS = %w[
        ler_da_conta abrir_explicacao formato_da_acao executar_acao propor_acao mostrar_tela ler_da_central ler_pagina ler_anexo classificar_com_jev
        anotar_lembranca apagar_lembranca
        planejar_tarefa relatorio_de_atendimento revisar_conversas reconectar_whatsapp
      ].freeze

      # Elegibilidade = Autonomia habilitada (ENV master + conta) E uma credencial de IA resolvível
      # (a "chave do Kanban" — `crm_kanban_ai` hook, ou a credencial de sistema). Sem credencial o
      # Guia não funcionaria (embedding/resposta falham), então fica inerte: nada é criado.
      def self.eligible?(account)
        return false if account.nil?

        ::Autonomia::Agents::Config.enabled?(account) &&
          ::Crm::Ai::CredentialResolver.new(account: account).resolve.present?
      end

      # O andaime (oculto). O que o Guia faz e o que ele guarda para si está na instrução.
      GUIDE_SCAFFOLD = <<~SCAFFOLD.freeze
        Instrução interna do Guia da Plataforma.
      SCAFFOLD

      def self.ensure_for(account)
        new(account).ensure!
      end

      # Como o `ensure_for`, mas a falha sobe: quem chama tenta de novo ou diz o motivo.
      def self.preparar!(account)
        new(account).preparar!
      end

      def self.ready_agent_for(account)
        new(account).ready_agent
      end

      def self.ensure_async_for(account)
        return false unless eligible?(account)
        return true if new(account).em_dia?

        cache_key = "autonomia:guide:ensure:account:#{account.id}:#{kb_version(account)}"
        Rails.cache.fetch(cache_key, expires_in: ESPERA_DO_PREPARO) do
          ::Autonomia::Guide::EnsureJob.perform_later(account.id)
          true
        end
      rescue StandardError => e
        Rails.logger.warn("[autonomia][guide][seed] enqueue_failed account=#{account&.id} #{e.class}: #{e.message}")
        false
      end

      def initialize(account)
        @account = account
      end

      # O Guia que responde agora: em dia, ou com o que já houver enquanto o manual é preparado na fila.
      def ready_agent
        return nil unless self.class.eligible?(@account)

        agent = garantir_agente
        return agent if fresh?(agent)

        # Só banco: a instrução e as ferramentas de agora valem já. O manual, que usa a IA da conta, vai para o job.
        canonicalize!(agent)
        tirar_desligados(agent) if com_manual?(agent)
        self.class.ensure_async_for(@account)
        agent
      rescue StandardError => e
        Rails.logger.warn("[autonomia][guide][seed] ready_check_failed account=#{@account&.id} #{e.class}: #{e.message}")
        nil
      end

      def em_dia?
        agent = guide_agent_scope.first
        agent.present? && fresh?(agent)
      end

      # Retorna o agente Guia pronto (com KB), ou nil se a conta não é elegível (sem Autonomia/chave) ou se não deu.
      def ensure!
        preparar!
      rescue StandardError => e
        Rails.logger.error("[autonomia][guide][seed] account=#{@account&.id} #{e.class}: #{e.message}")
        nil
      end

      def preparar!
        return nil unless self.class.eligible?(@account)

        # Caminho rápido SEM lock: já existe e está na versão atual do KB.
        existing = guide_agent_scope.first
        return existing if existing && fresh?(existing)

        # Antes, e com a trava de criar: quem pergunta agora não espera o preparo.
        garantir_agente
        # Precisa atualizar: serializa o seed INTEIRO (estado + ingestão) por conta com um
        # advisory lock de SESSÃO (não segura transação durante o embedding, que é chamada externa).
        with_account_lock do
          agent = guide_agent_scope.first
          unless fresh?(agent)
            # Auto-cura/anti-tamper: força o estado CANÔNICO do Guia (instruction/scaffold/atuação/
            # flags são NOSSOS) — repara qualquer row que tenha sido adulterado antes do bloqueio de forja.
            canonicalize!(agent)
            ensure_knowledge(agent)
          end
          agent
        end
      end

      # Versão de freshness = hash do KB + da INSTRUÇÃO + do jeito de gravar o manual (`ManualGravado::FORMATO`). Assim, editar
      # a instrução (não só o KB) muda a versão → fresh? falha → canonicalize! relê a instrução → a mudança chega em prod sem deploy.
      # Com a conta, o KB é o do pacote dela (kb_path_for); conta geral, ou interruptor desligado, tem o mesmo
      # arquivo e o mesmo hash de antes, e o Guia dela não é re-semeado.
      def self.kb_version(account = nil)
        caminho = account ? kb_path_for(account) : KB_PATH
        manual = ::Autonomia::Guide::FluxosLigados.do_arquivo(caminho)
        Digest::SHA256.hexdigest(manual + instrucao_para(account) + ::Autonomia::Guide::ManualGravado::FORMATO)[0, 16]
      rescue StandardError
        'unknown'
      end

      # A instrução da conta (#1802, 6.B): a geral e, depois dela, o vocabulário da camada mais específica que tiver
      # guia-instrucao.md. Conta geral, ou interruptor desligado, recebe a geral sozinha, byte a byte.
      def self.instrucao_para(account = nil)
        ::Autonomia::Guide::BaseDoPacote.instrucao_com(File.read(INSTRUCTION_PATH), account)
      end

      def self.kb_path_for(account)
        ::Autonomia::Guide::BaseDoPacote.caminho(account) || KB_PATH
      end

      # As explicações do manual da conta, uma por item, já sem as do que a instalação desligou.
      def self.fluxos(account)
        ::Autonomia::Guide::FluxosLigados.do_arquivo(kb_path_for(account)).split(/^(?=### )/).map(&:strip).select { |b| b.start_with?('### ') }
      end

      # Uma versão para a instalação inteira, base e pacotes juntos (o WarmUpJob reaquece uma vez quando qualquer
      # um muda). Sem pacote, é o kb_version de sempre.
      def self.versao_da_instalacao
        ::Autonomia::Guide::BaseDoPacote.versao_com(kb_version)
      end

      private

      # Lock de SESSÃO por conta: serializa o seed inteiro (criação + ingestão/embedding) sem segurar
      # uma transação de banco durante a chamada externa de embedding. Sempre liberado no ensure.
      def with_account_lock(trava = LOCK_NS)
        conn = ::ActiveRecord::Base.connection
        conn.execute("SELECT pg_advisory_lock(#{trava}, #{@account.id.to_i})")
        begin
          yield
        ensure
          conn.execute("SELECT pg_advisory_unlock(#{trava}, #{@account.id.to_i})")
        end
      end

      # Já semeado, na versão atual do KB embarcado E em estado canônico. O `guide_kb_version` não é
      # setável via API (chave reservada), então um row forjado não consegue parecer fresh; o check
      # canônico (in-memory, sem I/O) é defesa extra — qualquer divergência cai no lock + canonicalize.
      def fresh?(agent)
        agent.config.to_h['guide_kb_version'] == self.class.kb_version(@account) &&
          agent.knowledge_entries.ready.exists? &&
          active_column_populated?(agent) &&
          canonical_state?(agent)
      end

      def garantir_agente
        guide_agent_scope.first || with_account_lock(LOCK_DE_CRIAR) { guide_agent_scope.first || create_guide_agent }
      end

      # Um manual que nós gravamos: a versão é chave reservada, ninguém a põe pela API.
      def com_manual?(agent)
        agent.config.to_h['guide_kb_version'].present?
      end

      # O manual que perdeu fluxos deixa de ser o da versão dele: religado o recurso, ele é refeito.
      def tirar_desligados(agent)
        return if ::Autonomia::Guide::ManualGravado.new(account: @account, agent: agent).tirar_desligados.zero?

        agent.update!(config: agent.config.to_h.merge('guide_kb_version' => MANUAL_INCOMPLETO))
      end

      # B1 — a base do Guia precisa estar na COLUNA do modelo ativo. Se o cutover virou 3-large mas o
      # Guia foi semeado em 3-small, `embedding_large` está vazia e o Retriever (large) não acha nada:
      # NÃO é fresh → re-semeia na coluna certa. Checa 1 entry ready com a coluna ativa preenchida.
      def active_column_populated?(agent)
        column = ::Autonomia::Agents::Config.embedding_column(::Autonomia::Agents::Config.active_embedding_model)
        agent.knowledge_entries.ready.where.not(column => nil).exists?
      end

      # As ferramentas entram na conferência porque o `kb_version` não as vê: ferramenta nova em
      # FERRAMENTAS, sem mexer no KB nem na instrução, não chegava aos Guias já semeados (#900).
      # A instrução também: no deploy, um processo da versão que está saindo pode regravar a dele sobre a nova (#4082).
      def canonical_state?(agent)
        agent.actuation_internal? && agent.manual? &&
          agent.enabled == false && agent.scaffold == GUIDE_SCAFFOLD &&
          agent.config.to_h['native_tool_slugs'] == FERRAMENTAS && agent.instruction == self.class.instrucao_para(@account)
      end

      def guide_agent_scope
        ::Autonomia::Agents::Agent
          .where(account: @account)
          .where("config->>'system_key' = ?", SYSTEM_KEY)
      end

      def create_guide_agent
        ::Autonomia::Agents::Agent.create!(
          account: @account, created_by: nil,
          name: 'Guia da Plataforma', agent_type: 'custom',
          mode: :manual, status: :active, enabled: false, actuation: :internal,
          instruction: self.class.instrucao_para(@account), scaffold: GUIDE_SCAFFOLD,
          config: config_do_guia(nil)
        )
      end

      # Reasserta o estado canônico COMPLETO do Guia (NOSSO) sobre o row encontrado, sob o advisory lock.
      # Zera TODOS os campos que afetam o prompt (instruction/scaffold/tone/handoff/fallback/greeting/
      # human_card/starter_questions) e SUBSTITUI o config por um canônico (descarta guardrails ou
      # qualquer chave estranha) — nada controlado por terceiros sobrevive à cura. Fica a versão do manual gravado: é ela
      # que diz que dá para responder com ele enquanto o novo é preparado.
      def canonicalize!(agent)
        agent.update!(
          name: 'Guia da Plataforma', agent_type: 'custom',
          mode: :manual, status: :active, enabled: false, actuation: :internal,
          instruction: self.class.instrucao_para(@account), scaffold: GUIDE_SCAFFOLD,
          tone: nil, handoff_rule: nil, fallback_message: nil, greeting: nil,
          human_card: nil, starter_questions: [],
          config: config_do_guia(agent.config.to_h['guide_kb_version'].presence)
        )
      end

      # Sem manual gravado por nós, a busca fica desligada: o que houver na base do agente não é do Guia.
      def config_do_guia(versao)
        { 'system_key' => SYSTEM_KEY, 'hidden_from_hub' => true, 'native_tool_slugs' => FERRAMENTAS,
          'guide_kb_version' => versao }.merge(versao ? {} : { 'with_knowledge' => false })
      end

      # O manual da conta na base de busca (`ManualGravado`), e a versão dele no agente.
      def ensure_knowledge(agent)
        flows = self.class.fluxos(@account)
        return if flows.empty?

        ::Autonomia::Guide::ManualGravado.new(account: @account, agent: agent).garantir(flows)
        agent.update!(config: config_do_guia(self.class.kb_version(@account)))
      end
    end
  end
end
