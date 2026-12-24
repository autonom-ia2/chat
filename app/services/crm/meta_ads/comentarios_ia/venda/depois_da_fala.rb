# Vender na conversa (#4010): o que só vale quando a fala saiu inteira. Quem chama é o Responder, na mensagem única, ou o
# ChunkedDeliveryJob, no último pedaço.
#
# - `ofereceu`: a pessoa ouviu a oferta daquele cuidado.
# - `parou`: a atendente que a venda criou, sem nada à venda, passa a conversa para a equipe. É o servidor que passa, pelo estado, e não
#   o modelo: ela não tem o que informar, e a pessoa não pode ficar falando sozinha.
#
# A passagem é só dessa atendente. `Ativa.sem_nada_a_dizer?` é conferido de novo aqui, sob a trava: nenhum agente que já era da conta
# passa conversa por este caminho (o funil sem passagem segue sem avisar a equipe, #2154). Uma vez por episódio, pela marca de espera
# de `bot_handoff!`. Passar não é avisar: daqui não sai aviso da venda.
module Crm::MetaAds::ComentariosIa::Venda::DepoisDaFala
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  module_function

  # dados: { 'ofereceu' => id do cuidado, 'parou' => true }, ou nil. Nunca derruba a entrega.
  def call(conversation, agent_inbox, dados)
    return if dados.blank?

    ofereceu!(conversation, dados['ofereceu']) if dados['ofereceu']
    passar!(conversation, agent_inbox) if dados['parou']
  rescue StandardError => e
    Rails.logger.warn("[comentarios_ia] venda: falhou depois da fala conversation=#{conversation.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
  end

  def ofereceu!(conversation, care_id)
    care = Crm::MetaAdsCommentCare.find_by(account_id: conversation.account_id, id: care_id)
    VENDA::Registrar.new(conversation: conversation, care: care, message: nil).ofereceu! if care
  end

  def passar!(conversation, agent_inbox)
    agent = Autonomia::Agents::Agent.find(agent_inbox.autonomia_agent_id)
    passou = false
    conversation.with_lock do
      if conversation.assignee_id.nil? && Autonomia::Agents::Operate.espelho_no_comando?(conversation, agent_inbox) &&
         VENDA::Ativa.sem_nada_a_dizer?(agent, conversation.inbox)
        conversation.bot_handoff!
        passou = true
      end
    end
    return unless passou

    Autonomia::Agents::Operate::EventLogger.handed_off(agent: agent, conversation: conversation, result: nil, reason: 'missing_knowledge')
    Rails.logger.info("[comentarios_ia] venda_parada_passou conversation=#{conversation.id} agent=#{agent.id}")
  end
end
