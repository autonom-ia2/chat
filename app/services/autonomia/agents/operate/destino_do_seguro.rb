# PARA QUEM A RESPOSTA SOBRE O SEGURO FOI ESCRITA (#4147). A consulta confere a pessoa por onde a resposta vai chegar
# (Carteira::NumeroDaConversa), e a IA ainda leva segundos para escrever. Se nesse meio-tempo a ficha passa para outro WhatsApp, ganha
# outro e-mail ou é juntada a outra, a mesma conversa entrega a outra pessoa. Por isso a consulta guarda o destino
# (`Tools::Delivery#seguro_para!`), e a hora de postar o confere de novo, com a conversa travada: mudou, a resposta não sai.
#
# NINGUÉM FICA PARADO (`seguir`): o turno é refeito uma vez, com uma consulta nova, que já vê o destino novo. Se não dá para refazer (a
# resposta já tinha começado a sair, o turno não tem mensagem de origem, quem perguntou é o número de antes, ou o destino mudou de
# novo), a equipe assume.
#
# A marca é um resumo do destino, preso à conversa: ela viaja no meta da entrega em pedaços, e os argumentos do job vão ao log.
module Autonomia::Agents::Operate::DestinoDoSeguro
  Operate = ::Autonomia::Agents::Operate
  META = 'destino_do_seguro'.freeze
  MOTIVO = 'destino_mudou'.freeze
  REFEITO = 'autonomia:destino_do_seguro:%<conversa>s:%<mensagem>s'.freeze
  # Enquanto o turno ainda pode ser refeito.
  GUARDA = Operate::PosseDoTurno::TTL

  module_function

  def marca(conversation)
    destino = ::Carteira::NumeroDaConversa.destino(conversation)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "autonomia-destino:#{conversation.id}:#{destino}")
  end

  # marca: a da consulta. Sem ela, o turno não falou de seguro. Chamar com a conversa relida.
  def mudou?(conversation, marca) = marca.present? && marca != self.marca(conversation)

  def no_meta(marca) = { META => marca }.compact

  # Fora da trava da conversa. comecou: algum pedaço da resposta já saiu. -> true quando o turno foi refeito.
  def seguir(conversation, agent_inbox, mensagem_id:, posse:, comecou: false)
    refeito = !comecou && refazer?(conversation, agent_inbox, mensagem_id, posse)
    chamar_a_equipe(conversation, agent_inbox) unless refeito
    refeito
  end

  def refazer?(conversation, agent_inbox, mensagem_id, posse)
    return false if mensagem_id.blank? || de_antes_da_troca?(conversation, mensagem_id)
    return false unless ::Redis::Alfred.set(format(REFEITO, conversa: conversation.id, mensagem: mensagem_id), 1, nx: true, ex: GUARDA.to_i)

    Operate::ReenfileirarTurno.call(conversation: conversation, message_id: mensagem_id, origem: :responder, quem_perdeu: agent_inbox,
                                    posse_de_quem_perdeu: posse)
  end

  # A IA não lê a pergunta de quem estava antes (Carteira::CorteDoHistorico): o turno refeito não teria o que responder.
  def de_antes_da_troca?(conversation, mensagem_id)
    escrita_em = conversation.messages.where(id: mensagem_id).pick(:created_at)
    escrita_em.present? && ::Carteira::CorteDoHistorico.depois_de?(escrita_em, conversation)
  end

  def chamar_a_equipe(conversation, agent_inbox)
    passou = conversation.with_lock do
      Operate.espelho_no_comando?(conversation, agent_inbox).tap { |no_comando| conversation.bot_handoff! if no_comando }
    end
    Operate::EventLogger.handed_off(agent: agent_inbox.agent, conversation: conversation, result: nil, reason: 'ai_unavailable') if passou
  end

  private_class_method :refazer?, :de_antes_da_troca?, :chamar_a_equipe
end
