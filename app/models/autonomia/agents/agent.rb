# == Schema Information
#
# Table name: autonomia_agents
#
#  id                :bigint           not null, primary key
#  actuation         :integer          default("external"), not null
#  agent_type        :string           default("support"), not null
#  config            :jsonb            not null
#  enabled           :boolean          default(FALSE), not null
#  fallback_message  :text
#  greeting          :text
#  handoff_rule      :text
#  human_card        :text
#  instruction       :text
#  mode              :integer          default("guided"), not null
#  name              :string           not null
#  scaffold          :text
#  starter_questions :jsonb            not null
#  status            :integer          default("draft"), not null
#  tone              :text
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  created_by_id     :bigint
#
# Indexes
#
#  idx_autonomia_agents_account_actuation               (account_id,actuation)
#  index_autonomia_agents_on_account_id                 (account_id)
#  index_autonomia_agents_on_account_id_and_agent_type  (account_id,agent_type)
#  index_autonomia_agents_on_account_id_and_status      (account_id,status)
#  index_autonomia_agents_on_created_by_id              (created_by_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (created_by_id => users.id)
#
module Autonomia
  module Agents
    class Agent < ApplicationRecord
      self.table_name = 'autonomia_agents'

      scope :kept, -> { where(deleted_at: nil) }
      belongs_to :deleted_by, class_name: 'User', optional: true

      def deleted?
        deleted_at.present?
      end

      # #3530: a agente é o ator do aviso "parou de atender ligações" no sino (Notification#push_event_data).
      def push_event_data
        { id: id, name: name }
      end

      include Avatarable
      # #1428 — versões do agente inteiro (gravar, voltar, versão da aplicação do Construtor).
      include Autonomia::Agents::AgentVersioning
      # #1428 (parte 3) — o Desfazer do último ajuste do "Mudar conversando" (piloto).
      include Autonomia::Agents::DesfazerAjuste
      # #1429 (F3) — "Atualizar com a nova base" e o Desfazer dela, pelo mesmo histórico de versões (Fase 2).
      include Autonomia::Agents::TrocaDaBase
      # #1426 (tema 4b) — as chaves do material escritas pelo sistema (conferências), protegidas do save.
      include Autonomia::Agents::ConfigDoMaterial
      # #1479 / #2723 — "Endereço e telefone" do agente (`config['atendimento']`), validado em todo caminho que grava.
      include Autonomia::Agents::DadosDoAtendimento
      # #3530 — as ligações de voz do agente (`config['calls']`), validadas em todo caminho que grava.
      include Autonomia::Agents::LigacoesDoAgente
      # #3729 — a versão de voz preparada da instrução, em sombra, a cada instrução nova.
      include Autonomia::Agents::PreparoDaVoz
      # #2881 — a marca do modelo pronto de ramo (listas do dono e ferramentas), protegida do save com cópia velha.
      include Autonomia::Agents::MarcaDoModeloPronto
      # #3211 — o agente contratado do catálogo: marca, acesso à seguradora e tipo fixo.
      include Autonomia::Agents::Contratado
      # #3504/#3518 — o que só a Lia tem: as ferramentas da base e o nome único (a troca leva o nome às escolhas).
      include Autonomia::Agents::AgenteDeCotacao

      belongs_to :account
      belongs_to :created_by, class_name: 'User', optional: true
      has_many :sources, class_name: 'Autonomia::Agents::Source',
                         foreign_key: :autonomia_agent_id, dependent: :destroy
      has_many :knowledge_entries, class_name: 'Autonomia::Agents::KnowledgeEntry',
                                   foreign_key: :autonomia_agent_id, dependent: :destroy
      has_many :build_threads, class_name: 'Autonomia::Agents::BuildThread',
                               foreign_key: :autonomia_agent_id, dependent: :nullify
      has_many :agent_inboxes, class_name: 'Autonomia::Agents::AgentInbox',
                               foreign_key: :autonomia_agent_id, dependent: :destroy
      has_many :inboxes, through: :agent_inboxes
      # Revisor v2: só as fontes APROVADAS pela IA Revisora alimentam o Construtor (resumos) e o
      # retrieval do Testar/Operar. needs_resend/needs_review ficam de fora.
      # #2487: e só as do agente: o material só de um post ou anúncio (care_id) não é do agente.
      has_many :accepted_sources, -> { accepted.da_agente }, class_name: 'Autonomia::Agents::Source',
                                  foreign_key: :autonomia_agent_id
      # Fase F: eventos de operação (replied/handed_off). delete_all = limpeza barata e
      # imutável ao destruir o agente; o Analytics consulta por autonomia_agent_id direto.
      has_many :events, class_name: 'Autonomia::Agents::AgentEvent',
                        foreign_key: :autonomia_agent_id, dependent: :delete_all
      # G2 — histórico de versões da instrução (auto-refresh/edição manual/rollback). delete_all =
      # limpeza barata e imutável ao destruir o agente (snapshots não têm callbacks).
      has_many :instruction_versions, class_name: 'Autonomia::Agents::InstructionVersion',
                                      foreign_key: :autonomia_agent_id, inverse_of: :agent,
                                      dependent: :delete_all
      # #3729: a versão de voz preparada da instrução, por hash (Voz::Preparo). Em sombra até o PR 3.
      has_many :voice_versions, class_name: 'Autonomia::Agents::VoiceVersion',
                                foreign_key: :autonomia_agent_id, inverse_of: :agent, dependent: :delete_all
      has_many :tools, class_name: 'Autonomia::Agents::Tool',
                       foreign_key: :autonomia_agent_id, inverse_of: :agent,
                       dependent: :destroy
      # #311 — subagentes especializados. Delegação ENTRE AGENTES; o handoff para pessoa continua
      # sendo o do CRM (Crm::Ai::HandoffExecutor), acionado pela instrução.
      has_many :specialists, class_name: 'Autonomia::Agents::Specialist',
                             foreign_key: :autonomia_agent_id, inverse_of: :agent,
                             dependent: :destroy
      # #284 (2b) — sugestões de FAQ extraídas de conversas resolvidas. delete_all: o banco já cascateia.
      has_many :faq_suggestions, class_name: 'Autonomia::Agents::FaqSuggestion',
                                 foreign_key: :autonomia_agent_id, inverse_of: :agent,
                                 dependent: :delete_all

      enum :status, { draft: 0, active: 1, paused: 2 }
      enum :mode, { guided: 0, manual: 1 }
      # Modo vazio (`""`/`null` na API) virava erro do banco, e a mensagem do Postgres levava a linha inteira (com a
      # instrução e o andaime ocultos) ao log e ao Sentry. Validado aqui, vira 422 sem a linha (revisão adversarial
      # do #1492).
      validates :mode, presence: true
      # V2.1 — onde o agente atua. external (atende clientes, comportamento atual) /
      # internal (copiloto da equipe, nunca fala com cliente) / both. Default external.
      enum :actuation, { external: 0, internal: 1, both: 2 }, prefix: :actuation

      # `insurance_quote` é o Agente de Cotação (PRD §18-19), e não nasce pelo construtor
      # conversacional: a instrução dele é mantida pela Autonom.ia e a corretora não a edita — ela
      # escolhe nome, horário e comportamento, e o resto vem de `Insurance::QuoteAgent::Builder`.
      # A regra tem nome (`instrucao_mantida?`) e guarda em cada escritor da coluna, abaixo.
      AGENT_TYPES = %w[support sdr reception onboarding scheduler reactivation custom
                       insurance_quote].freeze

      # Levantado por qualquer caminho que tente escrever a instrução de um agente cuja instrução é
      # mantida pela Autonom.ia. A API devolve 422 com `autonomia.agents.instrucao_mantida`.
      class InstrucaoMantida < StandardError; end
      # #3211 — a mesma recusa no agente contratado do catálogo, que a API responde com o texto dele (o da
      # `InstrucaoMantida` nomeia o Agente de Cotação). Quem resgata `InstrucaoMantida` pega as duas.
      InstrucaoDoContratado = Class.new(InstrucaoMantida)

      # #1514 (decisão do Rodrigo, 17/10/2026) — o Construtor ("Mudar conversando") não aplica em agente MANUAL: a
      # instrução dele é a que o dono escreveu, e a gerada pelo Construtor ficaria visível no GET e no histórico.
      # A API devolve 422 com `autonomia.agents.modo_manual`.
      class ModoManual < StandardError; end

      # Tetos PRÓPRIOS de `tone` e `instruction`. O ApplicationRecord aplica um teto genérico
      # anti-DOS a toda coluna de texto (255 para string, 20.000 para text) e só sai da frente
      # quando o model declara a sua própria validação de tamanho. Declarar aqui evita mexer na
      # constante global, que protege a aplicação inteira.
      # O `instruction` é o PLAYBOOK do agente e cresce a cada ajuste do dono; 20.000 apertava um
      # agente com cenários de verdade (o primeiro caso real chegou a 77% do teto antigo). 50.000 apertou o agente
      # contratado de seguro viagem (#3211, ~48.000): o teto passou a 100.000 (decisão do Rodrigo, 26/11/2026).
      MAX_TONE_LENGTH = 1_000
      MAX_INSTRUCTION_LENGTH = 100_000

      validates :name, presence: true
      validates :agent_type, inclusion: { in: AGENT_TYPES }
      validate :instrucao_mantida_fica_guiada
      validate :tipo_do_agente_de_cotacao_e_fixo
      validates :tone, length: { maximum: MAX_TONE_LENGTH }, allow_nil: true
      validates :instruction, length: { maximum: MAX_INSTRUCTION_LENGTH }, allow_nil: true
      # #1196 — a página da agenda da IA só pode ser página nova da própria conta.
      validate :pagina_de_agendamento_da_conta, if: :will_save_change_to_config?
      # Quem atende: `operating?`, `atende_cliente?` e, desde o #1366, `tem_onde_trabalhar?` (validação de ativar e parada
      # automática). Moram juntos em Autonomia::Agents::OndeTrabalhar.
      include ::Autonomia::Agents::OndeTrabalhar
      # O espelho (AgentBot) de cada vínculo segue o agente: liga/desliga, nome e conversas ao excluir. Autonomia::Agents::Espelhos.
      include ::Autonomia::Agents::Espelhos
      # #4010: parou (ou foi excluído) numa caixa que vende. O excluído já sai com os vínculos arquivados, na mesma transação.
      include ::Crm::AvisaDirectParado
      after_update_commit -> { avisar_direct_parado(agent_inboxes.where('deleted_at IS NULL OR deleted_at > ?', 1.minute.ago).pluck(:inbox_id)) },
                          if: -> { !atende_cliente? && saved_changes.keys.intersect?(%w[status enabled deleted_at actuation]) }

      store_accessor :config, :model, :temperature, :business_hours, :max_turns, :guardrails
      # V2.1 — hint de construção: o dono declarou que o agente terá (ou não) base de conhecimento.
      # Reflexo no jsonb `config` (sem migração); o Construtor já lê via with_knowledge?.
      store_accessor :config, :with_knowledge
      # #312 — ferramentas NATIVAS ligadas neste agente (slugs do Tools::Registry). A nativa é
      # declarada em código; aqui só se escolhe quais ligar. Vazio = nenhuma.
      store_accessor :config, :native_tool_slugs
      # #1196 — a página de agendamento da agenda da IA; escolhê-la liga `horarios_disponiveis` e `agendar_reuniao`.
      store_accessor :config, :booking_page_id
      # Fase D: handoff real configurável por agente (jsonb `config`, sem migração).
      # handoff_strategy ∈ Operate::HANDOFF_STRATEGIES; default conservador = 'none'
      # (comportamento da Fase C: só mensagem graciosa + bot_handoff!, conversa fica unassigned).
      # handoff_target_id = id do User (assign_member) ou Team (assign_team) alvo.
      store_accessor :config, :handoff_strategy, :handoff_target_id
      # Revisor v2: MAPA DE TEMAS + confiança geral da base, gravados por Reviewer.recompute_overall!
      # no jsonb `config` (sem migração). Alimentam a UI de Conhecimento e o Construtor (NÃO o
      # jbuilder do agente expõe instruction/scaffold; estes 3 são seguros de expor).
      store_accessor :config, :topic_map, :knowledge_confidence, :knowledge_summary
      # #3 INSTRUÇÃO VIVA (B): token de coalescência do refresh debounced da instrução. Uma rajada de
      # uploads grava tokens sucessivos; só o ÚLTIMO RefreshInstructionJob enfileirado (token corrente)
      # roda — os anteriores viram no-op. Vive no jsonb `config` (sem migração); NÃO é exposto pelo
      # jbuilder (não está na lista de campos seguros do serializer) e nunca vaza a instrução.
      store_accessor :config, :knowledge_refresh_token
      # #284 (Entrega 2a) — porta de engajamento: público-alvo (árvore de condições) e horário de
      # atuação. Ambos no jsonb `config` (sem migração); vazios = o agente atende como sempre.
      # `audience_unknown_contact`: o que fazer com conversa SEM contato quando há público-alvo —
      # 'respond' (padrão; nil = respond) | 'handoff'. Ignorada com público vazio.
      store_accessor :config, :audience, :response_window, :audience_unknown_contact
      validates_with ::Autonomia::Agents::AudienceValidator
      validates :response_window, inclusion: { in: ::Autonomia::Agents::Operate::EngagementGate::RESPONSE_WINDOWS },
                                  allow_blank: true
      validates :audience_unknown_contact,
                inclusion: { in: ::Autonomia::Agents::Operate::EngagementGate::UNKNOWN_CONTACT_POLICIES },
                allow_blank: true

      # #284 (2b) — geração de sugestões de FAQ ao resolver conversas (config['faq_suggestions']; SEM
      # store_accessor — o nome colidiria com a associação has_many :faq_suggestions). DESLIGADA por
      # padrão: só o `true` explícito (boolean ou a string 'true' do jsonb) liga; ausente/false = zero
      # mudança e zero custo.
      def faq_suggestions_enabled?
        ActiveModel::Type::Boolean.new.cast(config.to_h['faq_suggestions']) == true
      end

      # #3606 — ler as anotações internas da equipe (só a versão neutra, NotaParaOAgente) na memória da conversa, na voz
      # e no texto. DESLIGADA por padrão (decisão do Rodrigo, 10/12): só o `true` explícito liga; ausente/false = a regra
      # do #1630, nenhuma nota escrita por pessoa vai ao modelo, e a neutralização não roda. A tela vem em PR próprio.
      NOTAS_DA_EQUIPE = 'notas_da_equipe'.freeze

      def le_notas_da_equipe?
        ActiveModel::Type::Boolean.new.cast(config.to_h[NOTAS_DA_EQUIPE]) == true
      end

      # C3 (custo): agente declarado SEM base de conhecimento. ATENÇÃO ao default histórico: a
      # AUSÊNCIA da chave `with_knowledge` significa COM base (true) — só o `false` explícito
      # (boolean ou a string 'false', como o jsonb pode guardar) desliga. Usado p/ pular o
      # retrieval/embedding no Answerer (agente sem base não paga embedding por mensagem nem
      # usa entries residuais). Mesmo contrato do jbuilder (`with_knowledge != false`).
      def knowledge_disabled?
        [false, 'false'].include?(config.to_h['with_knowledge'])
      end

      # A INSTRUÇÃO É MANTIDA PELA AUTONOM.IA (#380). Depois de #380 o prompt do Agente de Cotação é o
      # arquivo do deploy com as escolhas da corretora; a coluna `instruction` virou retrato do
      # nascimento. Todo caminho que ainda escrevia a coluna depois do nascimento — edição manual pelo
      # hub, rollback G2, refresh de conhecimento, "Ajustar com IA" — passaria a gravar um texto que o
      # agente não lê, e o cartão mentiria "salvo". A regra mora aqui, num predicado só; quem escreve
      # a coluna (abaixo e nos controllers) consulta este predicado, nunca o tipo direto.
      # Ou o agente contratado do catálogo (#3211).
      def instrucao_mantida?
        agent_type == 'insurance_quote' || contratado?
      end

      # A IA do CRM deixa de fora só a Lia; o agente pronto contratado é tratado como qualquer agente — Rodrigo, 24/11.
      # Lido pela F1 (`Crm::Ai::FatosDaConversa.agente_protegido?`) e pela promessa do robô (`Crm::Ai::HandoffExecutor`).
      def protegido_no_crm?
        agent_type == 'insurance_quote'
      end

      # A guarda que cada escritor da coluna chama na primeira linha (`apply_builder_config!`,
      # `refresh_instruction!`, `restore_instruction!`). Um lugar só: quem ganhar um escritor novo
      # chama isto, e a mutação que a remove de um deles reprova a spec daquele caminho.
      def recusar_se_instrucao_mantida!
        raise erro_da_instrucao_mantida if instrucao_mantida?
      end

      # A guarda do Construtor contra agente manual (#1514): na porta (build_threads), no fechamento e de novo
      # sob a trava do agente, que é o último lugar antes da escrita (pode ter passado a manual durante a geração).
      def recusar_se_modo_manual!
        raise ModoManual if manual?
      end

      # A INSTRUÇÃO QUE VAI AO MODELO (#380). Para o Agente de Cotação é o arquivo do deploy com as
      # escolhas da corretora guardadas em `config` (`QuoteAgent::Builder.instrucao_do_principal`):
      # um agente já criado recebe o texto novo sem ser recriado, como o especialista desde a
      # entrega 3 (`Specialist#instrucao_do_sistema`). Para os demais — e para o de cotação criado
      # antes de as escolhas serem guardadas — a coluna, como sempre. Quem monta o prompt
      # (`PromptBuilder#instructions`) lê daqui, nunca de `instruction` direto.
      # O contratado do catálogo (#3211): o arquivo do modelo com a marca, montado a cada turno (`Contratados::Instrucao`).
      def instrucao_do_sistema
        ::Autonomia::Agents::Contratados::Instrucao.renderizar(self) ||
          ::Autonomia::Insurance::QuoteAgent::Builder.instrucao_do_principal(self) || instruction
      end

      # AS FERRAMENTAS NATIVAS QUE VALEM PARA ESTE AGENTE (fatia 2 do #420). Para o Agente de Cotação, a
      # lista do deploy (`QuoteAgent::Builder.ferramentas_mantidas`); para os demais, `native_tool_slugs`.
      # Quem monta o catálogo do turno (`Tools::Registry.for_agent`) lê daqui.
      # A agenda (#1196) liga junto com a escolha da página (`config['booking_page_id']`): escolher a página é ligar.
      # O mapa e o contato da página (#1479 F3) ligam do mesmo jeito, com a flag da conta (`CartaoDaPagina.com_cartoes`).
      # O contratado do catálogo (#3211): as do modelo, fixas (`Contratados.ferramentas`), nunca `native_tool_slugs`.
      # #3505: por cima delas, a agenda e os cartões, como no agente comum (os blocos "Marca reuniões" e "Endereço e
      # telefone" da página): ligar o bloco dá a ferramenta de verdade, sem tocar na instrução do modelo.
      # #3504: na Lia, a agenda e o mapa e o contato se somam às do deploy, pelos mesmos gatilhos dos outros agentes (a
      # página escolhida, o telefone do bloco "Endereço e telefone"). As de cotação continuam as do deploy.
      # #3824: e a memória sob demanda, com a flag da conta, no agente que fala com o cliente (`ConsultarHistorico`).
      # #4030: e os seguros do cliente, com a flag da conta que tem a carteira de seguros (`SegurosDoCliente`).
      def ferramentas_nativas
        nativas = ::Autonomia::Agents::Tools::Native
        slugs = nativas::CartaoDaPagina.com_cartoes(self, nativas::Agenda.com_agenda(self, ferramentas_da_base))
        nativas::SegurosDoCliente.com_seguros(self, nativas::ConsultarHistorico.com_historico(self, slugs))
      end

      # Aplica config gerada pelo Construtor (token-guarded — análogo a ai_guarded_update do
      # EmailCampaign). `build_token` é o token ativo do BuildThread; a escrita só vence se este
      # ainda for o token da geração corrente (idempotência anti-supersede). `attrs` já vem mapeado
      # do schema do Builder para colunas (incluindo instruction/scaffold ocultos). Retorna true se
      # esta geração ganhou a escrita.
      # `esperado` (#1428, correção do ajuste do piloto): o updated_at que a escrita espera achar, conferido sob a trava;
      # se o agente mudou por outro caminho (uma volta de versão), não escreve e devolve :agente_mudou.
      def apply_builder_config!(build_token, attrs, esperado: nil)
        @escrita_do_construtor_mudou = nil
        recusar_se_instrucao_mantida!
        recusar_se_modo_manual!
        return false if build_token.blank?

        transaction do
          thread = build_threads.where(build_token: build_token).lock.first
          next false if thread.nil? || !thread.processing?

          # #18 — AJUSTES CONCORRENTES (deadlock-free): o id da BuildThread é monotônico (sessão de
          # ajuste mais nova = id maior). Se existe QUALQUER thread mais nova deste agente, esta é stale
          # → no-op (o ajuste mais NOVO vence). É só um SELECT escopado ao agente (sem lock do agente,
          # sem marcação, sem ordem de lock invertida) → não há deadlock com este `lock` na própria
          # thread. Criação (thread única) nunca tem uma mais nova → aplica normal.
          # Escopado à MESMA conta: uma thread legada cross-account (que o runtime aborta, T5)
          # não pode bloquear o apply de um ajuste legítimo por parecer "mais nova".
          next false if build_threads.where(account_id: account_id).where('id > ?', thread.id).exists?

          # Merge no jsonb `config` em vez de substituí-lo: preserva model/temperature/business_hours/
          # max_turns já setados (o Construtor só gera `guardrails`). Substituir zeraria a config a
          # cada "Ajustar com IA". A versão da aplicação leva como autor quem conversava (#1428).
          apply_builder_attributes!(attrs, thread.created_by_id, esperado)
        end
      end

      # #2984 — a última escrita do Construtor neste objeto mudou alguma coluna do agente? false quando a escrita não
      # venceu ou gravou o agente igual ao que já era.
      def escrita_do_construtor_mudou?
        @escrita_do_construtor_mudou == true
      end

      # #3 INSTRUÇÃO VIVA — Atualiza a instrução fora do fluxo do Construtor (a KB mudou, não há
      # BuildThread em geração). Escrita CONDICIONAL ATÔMICA (G1, anti-corrida check→write): só
      # vence se o agente CONTINUA `guided` (modo manual = instrução escrita à mão pelo usuário,
      # intocável pelo refresh automático) E a instrução no banco ainda é a que o refresh fotografou
      # (`expected_instruction` — uma edição concorrente do painel perde de propósito). Toca SÓ a
      # coluna `instruction` (oculta); `config` — topic_map/knowledge_summary/confidence — acabou de
      # ser gravado por recompute_overall! no mesmo agente, então NÃO é tocado (preservado por
      # omissão). Não dispara recompute_overall! de volta (não mexe em config/sources): sem loop.
      # Nenhum callback do Agent (Espelhos) depende de `instruction` → update_all é seguro. Retorna true se ganhou a escrita.
      def refresh_instruction!(new_instruction, expected_instruction:)
        recusar_se_instrucao_mantida!
        rows = self.class.kept.where(id: id, mode: self.class.modes[:guided], instruction: expected_instruction)
                   .update_all(instruction: new_instruction, updated_at: Time.current)
        reload if rows.positive?
        rows.positive?
      end

      # #3 INSTRUÇÃO VIVA (B): grava um token de coalescência novo no jsonb `config` e o retorna.
      # Usado por RefreshInstructionJob.enqueue p/ deduplicar a rajada de uploads. P2 (Onda 6) —
      # escrita ATÔMICA por chave (jsonb_set): toca SÓ `knowledge_refresh_token`, sem read-modify-write,
      # fechando a corrida de config end-to-end (não clobbera topic_map/knowledge_* nem um save do
      # PanelTune que ocorra entre o reload e o write). Nenhum callback do Agent depende do token → update_all é seguro.
      def bump_knowledge_refresh_token!
        token = SecureRandom.hex(8)
        self.class.kept.where(id: id).update_all(
          ['config = jsonb_set(COALESCE(config, \'{}\'::jsonb), \'{knowledge_refresh_token}\', ?::jsonb, true), updated_at = ?',
           token.to_json, Time.current]
        )
        token
      end

      private

      def apply_builder_attributes!(attrs, autor_id, esperado = nil)
        with_lock do
          next false if deleted?
          next :agente_mudou if esperado && updated_at.iso8601(6) != esperado

          # Relido sob a trava: o agente pode ter passado a manual durante a geração (#1514).
          recusar_se_modo_manual!
          versionar_aplicacao_do_construtor(autor_id) do
            merged = attrs.dup
            # #3622: a voz que acompanha o nome é decidida aqui, com a origem relida sob a trava.
            merged[:config] = Autonomia::Agents::VozDoNome.sob_a_trava(config.to_h, attrs[:config]) if attrs.key?(:config)
            update!(merged)
            # #2984 — decidido aqui, sob a trava: uma edição de outra pessoa logo depois não entra na conta.
            @escrita_do_construtor_mudou = saved_changes.except('updated_at').present?
            true
          end
        end
      end

      # O modo manual é o que expõe a coluna no jbuilder e a aceita pela API; um agente de instrução
      # mantida nunca entra nele — por qualquer caminho de escrita, não só pelo controller.
      def instrucao_mantida_fica_guiada
        return unless instrucao_mantida? && manual?

        errors.add(:mode, I18n.t(contratado? ? 'autonomia.contratados.instrucao_mantida' : 'autonomia.agents.instrucao_mantida'))
      end

      # Defesa na gravação; a ferramenta confere de novo ao rodar (a página pode ser apagada depois).
      def pagina_de_agendamento_da_conta
        errors.add(:booking_page_id, :invalid) unless ::Autonomia::Agents::Tools::Native::Agenda.pagina_valida?(self)
      end

      # O TIPO É O INSUMO DA REGRA (#380, rodada 3). `instrucao_mantida?` é o tipo; se o tipo pudesse
      # mudar depois do nascimento, toda guarda acima se desmontava em dois passos (`agent_type: 'custom'`
      # e depois a instrução própria), e com ele iam a leitura do manual do especialista, a unicidade de
      # `JaExiste` e o `show` da aba Cotação. Depois de persistido, ninguém entra nem sai de
      # `insurance_quote` — por PATCH, Construtor ou `update!` de qualquer caminho. O NASCIMENTO fica
      # livre: é o Builder quem cria (a API genérica recusa na porta, `AgentsController#create`).
      def tipo_do_agente_de_cotacao_e_fixo
        return unless persisted? && agent_type_changed?
        return unless [agent_type_was, agent_type].include?('insurance_quote')

        errors.add(:agent_type, I18n.t('autonomia.agents.instrucao_mantida'))
      end
    end
  end
end
