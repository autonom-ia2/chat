# O LADO DO RESPONDER COM QUEM É PRÓXIMO DO DONO (#4009). Incluído no `Operate::Responder`.
#
# Conversa pessoal: o agente não responde. Passa a conversa a quem marcou a pessoa, pelo caminho da porta de engajamento
# (`bot_handoff!` sob lock, uma vez por episódio), com um evento e uma nota que só a equipe lê. Se quem marcou não pode
# receber, vale a regra da Atribuição (Crm::Entrega, `dono`). Sem ninguém online, o robô segue no nome: a próxima mensagem
# passa pela mesma pergunta, e a que for da empresa é respondida; a pessoal segue calada, sem nota repetida.
#
# A regra da Atribuição pode levar a conversa a outro agente de IA: ele faz a mesma pergunta no turno da passagem e, sendo
# pessoal, cala sem devolver (Operate::ResponderAPassagem). Por isso a nota sai daqui também nesse caso.
module Autonomia::Agents::Operate::ComPessoaProxima
  MOTIVO = 'pessoa_proxima'.freeze
  NOTAS = 'conversations.messages.close_person'.freeze

  private

  def quem_fala
    @quem_fala ||= ::Autonomia::Agents::QuemFala.new(@conversation.contact, inbox: @conversation.inbox, agent: @agent,
                                                                            conversation: @conversation)
  end

  # -> o Result de quem não responde, ou nil para o turno seguir. Fora de pessoa próxima, não custa nada. Se alguém da
  # equipe já respondeu, o turno segue e cala por isso (Responder#perform), sem passar nada. Só marcar a empresa num story
  # (#4011) não traz pedido: nem pergunta ao modelo.
  def parado_por_pessoa_proxima
    return if !quem_fala.proxima? || pessoa_respondeu?
    return if !marcacao&.so_ela? && assunto_da_empresa?

    passar_a_quem_marcou
    self.class::Result.skipped(MOTIVO)
  end

  def assunto_da_empresa?
    ::Autonomia::Agents::Operate::AssuntoComPessoaProxima.new(agent: @agent, mensagem: mensagem_da_pessoa,
                                                              historico: conversa_com_as_falas.itens).da_empresa?
  end

  # A foto e o arquivo sem texto também são mensagem: o modelo sabe que vieram, não o que mostram.
  def mensagem_da_pessoa
    [query.presence, ('[a pessoa respondeu a um story da empresa]' if story_no_turno&.resposta?),
     ('[a pessoa mandou uma foto]' if media.images.any?), ('[a pessoa mandou um arquivo]' if media.documents.any?)].compact.join("\n")
  end

  def passar_a_quem_marcou
    passou = false
    @conversation.with_lock do
      # Enquanto o modelo lia, a equipe pode ter respondido, ou a pessoa ter escrito de novo: aí quem decide é o turno da mensagem
      # nova, que pode ser um pedido da empresa.
      if com_o_agente? && !pessoa_respondeu? && !turno_superado?
        robo_no_nome!
        @conversation.bot_handoff!(motivo: MOTIVO, dono: quem_fala.marcou)
        passou = true
      end
    end
    return unless passou

    ::Autonomia::Agents::Operate::EventLogger.skipped(agent: @agent, conversation: @conversation, reason: MOTIVO)
    nota_da_pessoa_proxima
  rescue StandardError => e
    Rails.logger.warn("[autonomia][operate] pessoa_proxima_falhou agent=#{@agent.id} conv=#{@conversation.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: @conversation.account).capture_exception
  end

  # A conversa aberta sem robô nem pessoa no nome também é do agente que a responderia. À espera de uma pessoa, já foi passada.
  def com_o_agente?
    bot_still_in_command? ||
      (@conversation.assignee_agent_bot_id.nil? && !@conversation.bot_handoff_waiting? && still_eligible?)
  end

  # Sem robô no nome, a passagem não deixa a marca de espera.
  def robo_no_nome!
    @conversation.update!(ai_assignee: @agent_inbox.agent_bot) if @conversation.assignee_agent_bot_id.nil?
  end

  def nota_da_pessoa_proxima
    @conversation.reload
    nota_para_a_equipe(texto_da_nota)
  end

  def nota_para_a_equipe(texto)
    Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: texto, message_type: 'outgoing', private: true, sender_type: 'AgentBot',
        sender_id: @agent_inbox.agent_bot_id, content_attributes: { 'autonomia_agent_id' => @agent.id }
      )
    ).perform
  end

  # Quem lê é a equipe inteira: a nota diz de quem a pessoa é próxima e de quem é a vez.
  def texto_da_nota
    I18n.with_locale(@conversation.account.locale) do
      nome = primeiro_nome(@conversation.contact.name) || I18n.t("#{NOTAS}.someone")
      responsavel = primeiro_nome(@conversation.assignee&.available_name)
      marcou = primeiro_nome(quem_fala.marcou&.available_name)
      next I18n.t("#{NOTAS}.passed_note", name: nome, owner: responsavel) if responsavel
      next I18n.t("#{NOTAS}.waiting_note", name: nome, owner: marcou) if marcou

      I18n.t("#{NOTAS}.waiting_note_without_owner", name: nome)
    end
  end

  # A primeira parte com maiúscula e minúscula: no Instagram o nome costuma começar por um emoji. Alfabeto que não tem as
  # duas (japonês, árabe) fica com a primeira parte.
  def primeiro_nome(nome)
    partes = nome.to_s.split
    partes.find { |parte| parte.upcase != parte.downcase } || partes.first
  end
end
