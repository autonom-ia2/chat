# O agente ainda desligado responde a UMA conversa, a do teste que a pessoa faz nos Primeiros passos (#4087), e a mais
# nenhuma, até ela ligar de vez.
#
# Para todo o resto ele segue rascunho: não atende, não é opção para os colegas nem conta como caixa atendida. O vínculo do
# teste nasce arquivado (`deleted_at`), então nenhuma lista, contagem ou escolha de quem atende o enxerga. A única exceção
# está em `QuemResponde.agent_inbox` e `Operate.vinculo_que_atenderia`, que perguntam aqui se a conversa é a do teste.
#
# A marca mora em `accounts.internal_attributes`, que nenhuma API da conta grava. Sem ela, vencida (24 h) ou apontando para
# outra conversa, o agente fica calado.
class Autonomia::Agents::Teste
  CHAVE = 'agente_em_teste'.freeze
  PRAZO = 24.hours
  # A conversa do teste, dentro da marca. Desfazer tira só isto: o teste continua esperando a certa.
  DA_CONVERSA = %w[conversa_id mensagem_id como].freeze

  def self.vinculo(conversation)
    new(conversation.account).vinculo(conversation)
  end

  # Quem termina uma entrega em pedaços que começou no teste: o vínculo dele ou, se a pessoa ligou o agente no meio da
  # resposta, a porta nova do mesmo agente.
  def self.vinculo_da_entrega(conversation, vinculo_id)
    em_teste = vinculo(conversation)
    return em_teste if em_teste&.id == vinculo_id

    da_caixa = { inbox_id: conversation.inbox_id, account_id: conversation.account_id }
    antigo = vinculos.find_by(id: vinculo_id, **da_caixa)
    ::Autonomia::Agents::AgentInbox.kept.porta.find_by(autonomia_agent_id: antigo.autonomia_agent_id, **da_caixa) if antigo
  end

  # Os do teste nascem arquivados. O que já trabalhou na caixa e saiu foi arquivado depois, e não é um deles.
  def self.vinculos
    ::Autonomia::Agents::AgentInbox.area.where('deleted_at <= created_at')
  end

  def initialize(account)
    @account = account
  end

  # O teste de agora, ou nil. Desligada a flag, a tela some, e o agente se cala junto.
  def marca
    return unless @account.feature_enabled?(::Onboarding::Montagem::NaFila::FLAG)

    atual = @account.internal_attributes.to_h[CHAVE]
    atual if atual.is_a?(Hash) && atual['comecou_em'].to_f > PRAZO.ago.to_f
  end

  # O teste desta caixa: outra sessão pode ter começado o de outra.
  def marca_da(inbox)
    atual = marca
    atual if atual && atual['caixa_id'] == inbox.id
  end

  # O vínculo que responde a conversa, só se ela é a do teste.
  def vinculo(conversation)
    atual = marca
    return if atual.nil? || atual['conversa_id'] != conversation.id || atual['caixa_id'] != conversation.inbox_id

    vinculo_da(atual)
  end

  # Quem volta encontra o mesmo teste, com o mesmo texto no link. -> está em teste?
  def comecar!(agent:, inbox:, texto:)
    return false unless testavel?(agent) && !AgentBotInbox.exists?(inbox_id: inbox.id)

    travar do
      atual = marca
      next true if atual && atual.values_at('agente_id', 'caixa_id') == [agent.id, inbox.id]

      soltar_conversa!
      gravar('agente_id' => agent.id, 'caixa_id' => inbox.id, 'vinculo_id' => vinculo_de_teste!(agent, inbox).id,
             'texto' => texto.squish, 'comecou_em' => Time.current.to_f)
      true
    end
  end

  # A mensagem que chegou é a do link? Texto igual, letra por letra: quem escreve outra coisa é cliente, ou a pessoa diz na
  # tela que é o teste.
  def reconhecer!(conversation, message_id)
    atual = marca
    return false if atual.nil? || atual['conversa_id'] || atual['caixa_id'] != conversation.inbox_id

    mensagem = conversation.messages.incoming.find_by(id: message_id)
    return false if mensagem.nil? || mensagem.content.to_s.squish != atual['texto']

    assumir!(conversation, mensagem, como: 'texto')
  end

  # A conversa passa a ser a do teste e fica no nome do agente. -> passou?
  def assumir!(conversation, mensagem, como:)
    return false if ::Crm::WhatsappGroupDetector.group_conversation?(conversation)

    travar do
      atual = marca
      link = vinculo_da(atual)
      next false if link.nil? || atual['conversa_id'] || atual['caixa_id'] != conversation.inbox_id
      next false if Array(atual['nao_e']).include?(conversation.id)
      # O "oi" de um teste anterior, que ainda estava na fila, não é o deste.
      next false if mensagem.created_at.to_f < atual['comecou_em']

      gravar(atual.merge('conversa_id' => conversation.id, 'mensagem_id' => mensagem.id, 'como' => como))
      entregar!(conversation, link)
      vencer_depois(atual)
      true
    end
  end

  # "Não era este": a conversa volta para a equipe, e o teste espera a certa.
  def desfazer!(inbox)
    travar do
      atual = marca_da(inbox)
      next if atual.nil? || atual['conversa_id'].nil?

      soltar_conversa!
      gravar(atual.except(*DA_CONVERSA).merge('nao_e' => Array(atual['nao_e']) | [atual['conversa_id']]))
    end
  end

  # "Pedir a resposta de novo": alguém da equipe, ou a distribuição automática, pode ter ficado com a conversa.
  def retomar!(conversation)
    travar do
      link = vinculo(conversation)
      entregar!(conversation, link) if link
    end
  end

  # Largou o teste no meio: a conversa não fica presa no agente que não responde mais.
  def vencer!
    travar { encerrar! if marca.nil? }
  end

  # O agente passa a atender a caixa toda, e a conversa do teste segue com ele. `agent`: quem ligar quando o teste já venceu,
  # porque a pessoa levou dias para trazer a chave. -> nil, ou o motivo de não ter ligado.
  def ligar!(inbox, agent: nil)
    travar do
      link = vinculo_da(marca_da(inbox))
      agent = link.agent if link
      next :sem_teste unless testavel?(agent)

      conversa = conversas_no_nome(link).first if link
      resultado = ::Autonomia::Agents::Operate::InboxConnector.new(agent: agent, inbox: inbox, ativar: true).perform(connect: true)
      next resultado.error unless resultado.success?

      passar_a_porta!(conversa, link, resultado.agent_inbox) if conversa
      terminar_o_teste!(inbox, agent)
      nil
    end
  end

  private

  # NO KEY: quem grava uma mensagem só confere que a conta existe, e não espera por isto.
  def travar(&)
    @account.with_lock('FOR NO KEY UPDATE', &)
  end

  def gravar(nova)
    internos = @account.internal_attributes.to_h.except(CHAVE)
    @account.update!(internal_attributes: nova ? internos.merge(CHAVE => nova) : internos)
  end

  def testavel?(agent)
    agent.present? && agent.draft? && !agent.deleted? && !agent.actuation_internal? && agent.config.to_h['system_key'].blank?
  end

  def vinculo_da(atual)
    return if atual.nil?

    link = ::Autonomia::Agents::AgentInbox.includes(:agent, :inbox).find_by(id: atual['vinculo_id'], account_id: @account.id)
    link if link&.inbox && testavel?(link.agent)
  end

  def vinculo_de_teste!(agent, inbox)
    vinculos = self.class.vinculos
    vinculos.find_by(autonomia_agent_id: agent.id, inbox_id: inbox.id) ||
      vinculos.create!(agent: agent, inbox: inbox, account: @account, deleted_at: Time.current,
                       agent_bot: AgentBot.new(account: @account, name: agent.name, bot_type: :webhook, outgoing_url: nil))
  end

  def conversas_no_nome(link)
    link.inbox.conversations.where(status: :open, assignee_agent_bot_id: link.agent_bot_id)
  end

  def entregar!(conversation, link)
    ::Conversations::AssignmentService.new(conversation: conversation, assignee_id: link.agent_bot_id, assignee_type: 'AgentBot').perform
  end

  # Só se a conversa ainda é do agente: quem assumiu enquanto ele era ligado continua com ela. Se ele estava no meio de um
  # turno, a porta responde.
  def passar_a_porta!(conversation, link, porta)
    conversation.with_lock do
      next if conversation.assignee_id || conversation.assignee_agent_bot_id != link.agent_bot_id

      entregar!(conversation, porta)
      porta.responder_mensagem_pendente(conversation)
    end
  end

  # Vale também para a marca vencida: é por ela que se acha a conversa.
  def soltar_conversa!
    antiga = @account.internal_attributes.to_h[CHAVE]
    return if antiga.nil? || antiga['conversa_id'].nil?

    link = ::Autonomia::Agents::AgentInbox.find_by(id: antiga['vinculo_id'], account_id: @account.id)
    return if link&.inbox.nil?

    link.release_bot_conversations!
    # A resolvida ou adiada não reabre, e também não volta no nome de quem não responde mais.
    link.inbox.conversations.where(assignee_agent_bot_id: link.agent_bot_id).find_each { |conversa| conversa.update!(ai_assignee: nil) }
  end

  # Ligou aqui. O teste de outra caixa continua, a não ser que seja do mesmo agente: ligado, ele não faz mais teste, e a
  # conversa de lá volta para a equipe.
  def terminar_o_teste!(inbox, agent)
    atual = @account.internal_attributes.to_h[CHAVE].to_h
    return gravar(nil) if atual['caixa_id'] == inbox.id

    encerrar! if atual['agente_id'] == agent.id
  end

  def encerrar!
    soltar_conversa!
    gravar(nil)
  end

  def vencer_depois(atual)
    vence_em = Time.zone.at(atual['comecou_em']) + PRAZO
    ActiveRecord.after_all_transactions_commit do
      ::Autonomia::Agents::VencerTesteJob.set(wait_until: vence_em).perform_later(@account.id)
    end
  end
end
