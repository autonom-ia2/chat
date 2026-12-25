module Autonomia
  module Agents
    # Namespace-módulo da camada "Operar". Coexiste com o diretório homônimo
    # app/services/autonomia/agents/operate/*.rb (Zeitwerk: módulo + diretório de mesmo nome).
    # Mantém o guard-rail de teste (allowlist), fonte única consumida pelos gates do operate.
    module Operate
      # Predicado CANÔNICO de elegibilidade do operate (modelo instrução-dirigido). Re-deriva o
      # AgentInbox a partir do inbox ATUAL da conversa (a conversa pode ter mudado de caixa) e valida o
      # CONTRATO INTEIRO: feature habilitada na conta + conversa SEM responsável + agente ligado àquela
      # caixa + habilitado + ativo + não-interno + não-sistema + allowlist de teste. STATUS é irrelevante.
      # Usado pelo ReplyJob (decidir agir) E no momento de postar (Responder/ChunkedDelivery), com estado
      # FRESCO, para nunca postar se algo mudou durante a chamada de IA (humano assumiu, agente desligado,
      # conversa movida de caixa). Devolve o AgentInbox ou nil.
      # `iniciado_em`: quando o pedido que esta fala continua começou (#3719, decisão 16; ver `authorized_agent_inbox`).
      def self.eligible_agent_inbox(conversation, iniciado_em: nil)
        return if conversation.blank? || conversation.assignee_id.present?

        authorized_agent_inbox(conversation, iniciado_em: iniciado_em)
      end

      # O vínculo `agent_inbox` ainda responde a conversa: o contrato inteiro (`eligible_agent_inbox`), com estado fresco,
      # na MESMA caixa do agente. Usado a cada pedaço (ChunkedDeliveryJob) e antes da interação que sai depois do áudio
      # (InteracaoDepoisDoAudio, #1479).
      def self.no_comando?(conversation, agent_inbox)
        fresh = eligible_agent_inbox(conversation)
        fresh.present? && fresh.id == agent_inbox&.id
      end

      # AUTORIZAÇÃO, sem a POSSE DO TURNO (#313). É o contrato inteiro do `eligible_agent_inbox`
      # MENOS a exigência de a conversa estar sem responsável: feature ligada na conta + tenancy
      # fail-closed + agente ligado/ativo/não-interno/não-sistema + allowlist de teste.
      #
      # Existe porque a entrega ASSÍNCRONA não é uma resposta a uma mensagem: é o resultado de algo
      # que o cliente pediu e está esperando. Ter um humano na conversa não pode fazer a cotação
      # sumir — mas TAMBÉM não pode fazer o kill-switch da conta, o desligamento do agente ou a
      # allowlist de piloto sumirem junto. Por isso o assíncrono relaxa UM predicado nomeado, em vez
      # de abandonar o contrato.
      #
      # #3270: o agente contratado PAUSADO (os dias grátis acabaram e a conta não tem a liberação) não fala com cliente
      # por nenhum caminho do turno: a mensagem, o evento da cotação, a passagem e a entrega em segundo plano passam todos
      # por aqui. Nada muda na Atribuição: quem a conversa tem continua igual (`QuemResponde` não olha a pausa), e ela fica
      # com a equipe como fica quando o agente não responde.
      #
      # #3719 PR 3a: o Agente de Cotação também pausa (o mesmo `Gratis`), e para na hora com a Cotação bloqueada pelo
      # super admin. Decisão 16: o que começou ANTES da pausa ou do bloqueio termina e é entregue. Quem entrega em
      # segundo plano passa `iniciado_em` (quando a execução nasceu); o turno novo não passa, e o agente parado não fala.
      # `iniciado_em` pode vir como algo que se chama (`method(:iniciado_em)`): só é lido com o agente parado, então o
      # turno do agente que está atendendo não depende de o evento saber quando começou.
      def self.authorized_agent_inbox(conversation, iniciado_em: nil)
        agent_inbox = vinculo_que_atenderia(conversation)
        return if agent_inbox.nil?

        desde = parado_desde(agent_inbox.agent)
        return agent_inbox if desde.nil?

        inicio = iniciado_em.respond_to?(:call) ? iniciado_em.call : iniciado_em
        agent_inbox if inicio.present? && inicio < desde
      end

      # -> desde quando o agente não atende cliente pela cobrança: a pausa do plano ou o bloqueio da Cotação (o que
      # veio antes), ou nil. A porta da pausa continua sendo `Gratis.pausado?`, como antes do #3719: a data só é
      # calculada com o agente pausado, e a pausa sem data conhecida vale desde sempre.
      def self.parado_desde(agent)
        gratis = ::Autonomia::Agents::Contratados::Gratis
        pausa = (gratis.pausado_desde(agent) || Time.zone.at(0) if gratis.pausado?(agent))
        bloqueio = (::Autonomia::Insurance::Config.bloqueada_em(agent.account) if agent.agent_type == 'insurance_quote')
        [pausa, bloqueio].compact.min
      end

      # O contrato inteiro do `authorized_agent_inbox`, menos a pausa do contratado (#3270): o vínculo que falaria se o
      # agente não estivesse pausado. Só para quem precisa saber POR QUE ninguém respondeu (Contratados::AvisoDaPausa).
      def self.vinculo_que_atenderia(conversation)
        return if conversation.blank?
        return unless ::Autonomia::Agents::Config.enabled?(conversation.account)

        # TENANCY FAIL-CLOSED na LEITURA (par do validate do AgentInbox, que só protege a ESCRITA):
        # a query é escopada pela conta da conversa e o agente resolvido precisa ser da MESMA conta.
        # Um vínculo legado/corrompido (criado antes da validação ou por write que burla o Rails)
        # jamais pode fazer a conversa da conta A responder com agente/KB da conta B. Mismatch =>
        # comporta como "sem agente" (nil), nunca 500.
        # QUEM responde (#1433): a porta da caixa ou, com a Fase 2 ligada, o dono da conversa (área). Ponto único.
        agent_inbox = ::Autonomia::Agents::QuemResponde.agent_inbox(conversation)
        return if agent_inbox.nil?

        agent = agent_inbox.agent
        return unless agent && agent.account_id == conversation.account_id
        # O agente desligado só fala na conversa do teste (#4087).
        return unless agent.atende_cliente? || ::Autonomia::Agents::Teste.vinculo(conversation) == agent_inbox
        return unless test_allowlist_permits?(conversation, agent)
        # #3332: em grupo do WhatsApp a IA não fala por nenhum caminho do turno; a resposta iria para todos.
        return if ::Crm::WhatsappGroupDetector.group_conversation?(conversation)

        agent_inbox
      end

      # O espelho deste vínculo comanda a conversa (é o ai_assignee, ou a conversa está pending, legado) e ela não
      # está à espera de pessoa: só então uma passagem nova vale. Desde o #1377 o robô segue como ai_assignee depois
      # do `bot_handoff!` e a própria resposta dele reivindica a conversa, então "o espelho saiu" deixou de ser sinal
      # de passagem feita; o sinal é a marca de espera, gravada pelo `bot_handoff!` na mesma gravação e apagada
      # quando uma pessoa entra na conversa (ConversationBotHandoff). Chamar com estado fresco (dentro do with_lock).
      def self.espelho_no_comando?(conversation, agent_inbox)
        return false if conversation.bot_handoff_waiting?

        conversation.assignee_agent_bot_id == agent_inbox.agent_bot_id || conversation.pending?
      end

      # GUARD-RAIL DE TESTE (aditivo, FAIL-CLOSED). Quando o agente tem
      # `config['test_allowlist_phones']` (lista de números), ele SÓ pode atuar em conversas cujo
      # contato tenha telefone (E.164) batendo — só dígitos — com a lista. Permite testar em caixas
      # reais sem tocar clientes de verdade. Sem a lista => true (comportamento normal, zero
      # regressão). Telefone ausente/não-resolvível => FALSE (nunca responde no escuro; grupos
      # @g.us, com phone_number nil, ficam excluídos automaticamente).
      def self.test_allowlist_permits?(conversation, agent)
        list = Array(agent&.config&.dig('test_allowlist_phones'))
               .map { |phone| phone.to_s.gsub(/\D/, '') }.reject(&:blank?)
        return true if list.empty?

        phone = conversation&.contact&.phone_number.to_s.gsub(/\D/, '')
        return false if phone.blank?

        list.include?(phone)
      end
    end
  end
end
