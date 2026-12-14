# A PASSAGEM E A NOTA DA PAUSA (#3270): o agente contratado que responderia a conversa está pausado (os dias grátis
# acabaram e a conta não tem a liberação, `Contratados::Gratis`). O cliente não pode ficar sem resposta sem ninguém saber:
#
# - a conversa vai para a equipe pelo caminho de sempre do robô que passa (`bot_handoff!` com o motivo
#   `contratado_pausado`, sob a trava e só com o espelho no comando, como em `Operate::NaoSuportada`), e o evento
#   `handed_off` fica registrado. A entrega usa as regras de Atribuição de hoje: `Crm::Entrega::ParaIa.alvo` não devolve
#   a conversa ao agente que está passando, então ela vai para alguém da equipe (ou fica à espera de pessoa). Vale a cada
#   mensagem; depois da primeira, o espelho já não está no comando e nada se repete;
# - a equipe recebe uma mensagem PRIVADA, UMA vez por conversa (a marca `CHAVE` na própria nota): o cliente não recebe
#   nada e nenhum modelo lê. O texto é do catálogo do fork e não leva dado de ninguém.
#
# #3719 PR 3a: vale também para o Agente de Cotação pausado ou bloqueado pelo super admin (`Operate.parado_desde`), com a
# nota dele (a página da Cotação, não a do agente pronto; no bloqueio, quem resolve é a plataforma).
#
# Só quando a conversa estava com o agente: sem pessoa atribuída e com o contrato inteiro do turno, menos a pausa
# (`Operate.vinculo_que_atenderia`). A trava da conversa e a marca seguram a nota em dobro: duas mensagens juntas do
# cliente, ou um retry do job, não a repetem.
class Autonomia::Agents::Contratados::AvisoDaPausa
  CHAVE = 'autonomia_contratado_pausado'.freeze
  MOTIVO = 'contratado_pausado'.freeze

  # -> true quando passou a conversa ou deixou a nota; false quando não havia o que fazer (o agente não está pausado, a
  # conversa não é dele, ou ela já foi passada e a nota já existe).
  def self.postar(conversation)
    return false if conversation.blank? || conversation.assignee_id.present?

    agent_inbox = ::Autonomia::Agents::Operate.vinculo_que_atenderia(conversation)
    return false unless agent_inbox && ::Autonomia::Agents::Operate.parado_desde(agent_inbox.agent)

    passou, nota = passar_e_notar(conversation, agent_inbox)
    if passou
      ::Autonomia::Agents::Operate::EventLogger.handed_off(agent: agent_inbox.agent, conversation: conversation, result: nil,
                                                           reason: MOTIVO)
    end
    Rails.logger.info("[autonomia][contratados] pausa conv=#{conversation.id} agente=#{agent_inbox.agent.id} passou=#{passou} nota=#{nota.present?}")
    passou || nota.present?
  end

  # -> [passou, nota]. O lock relê a conversa: a passagem e a nota são decididas sobre o estado de agora. Uma pessoa que
  # assumiu a conversa entre a primeira olhada e o lock fica com ela: nada passa e nenhuma nota sai.
  # O lock é de uma cópia lida do banco, não do objeto de quem chamou: a conversa que acabou de nascer chega com o
  # `display_id` do gatilho do banco ainda marcado como mudado (Conversation#load_attributes_created_by_db_triggers), e o
  # Rails recusa travar registro com mudança não gravada. É o caso da conversa nova que a Atribuição entrega ao agente
  # pausado e chega aqui pelo evento de troca de dono (ReenfileirarTurno).
  def self.passar_e_notar(conversation, agent_inbox)
    passou = false
    nota = nil
    travada = ::Conversation.find(conversation.id)
    travada.with_lock do
      next if travada.assignee_id.present?

      if ::Autonomia::Agents::Operate.espelho_no_comando?(travada, agent_inbox)
        travada.bot_handoff!(motivo: MOTIVO)
        passou = true
      end
      nota = criar(travada, agent_inbox) unless postada?(travada)
    end
    [passou, nota]
  end

  # O `content_attributes` é JSON dentro de texto em produção: a busca é por texto, e a marca é conferida no hash.
  def self.postada?(conversation)
    conversation.messages.where(private: true).where('content_attributes::text LIKE ?', "%#{CHAVE}%")
                .any? { |mensagem| mensagem.content_attributes.to_h[CHAVE].present? }
  end

  def self.criar(conversation, agent_inbox)
    Messages::MessageBuilder.new(
      nil, conversation,
      ActionController::Parameters.new(
        content: I18n.with_locale(conversation.account.locale) { I18n.t(texto_da_nota(agent_inbox.agent)) },
        message_type: 'outgoing', private: true, sender_type: 'AgentBot', sender_id: agent_inbox.agent_bot_id,
        content_attributes: { CHAVE => true }
      )
    ).perform
  end

  def self.texto_da_nota(agent)
    return 'autonomia.contratados.pausado.nota' unless agent.agent_type == 'insurance_quote'

    if ::Autonomia::Insurance::Config.bloqueada?(agent.account)
      'autonomia.contratados.pausado.nota_cotacao_bloqueada'
    else
      'autonomia.contratados.pausado.nota_cotacao'
    end
  end

  private_class_method :passar_e_notar, :postada?, :criar, :texto_da_nota
end
