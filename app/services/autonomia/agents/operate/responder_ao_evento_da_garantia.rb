# O TURNO DO AGENTE DE SEGURO GARANTIA ACIONADO PELO LEMBRETE DE VENCIMENTO (#3991). É o turno de evento (`ResponderAoEvento`: a nota
# do sistema no lugar da pergunta, uma mensagem só, o silêncio como falha), herdado, com três diferenças, todas nesta classe:
#
#   1. O evento é o da emissão (`Tools::EventoDaGarantia`), sem execução. O contexto de entrega leva a marca dele.
#   2. A fala grava a marca em `EventoDaGarantia::CHAVE`, que é como a nova tentativa a acha.
#   3. A pausa do plano conta: o lembrete é uma iniciativa nova, não o fim de algo que começou antes dela.
#
# Quem decide a nova tentativa e a equipe é o `SeguroGarantia::LembreteDeVencimento`.
class Autonomia::Agents::Operate::ResponderAoEventoDaGarantia < Autonomia::Agents::Operate::ResponderAoEvento
  private

  def iniciado_em
    nil
  end

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca)
  end

  def post_reply!(text, interacao = nil, cartoes: {})
    content, formato = com_interacao(text, interacao)
    mensagem = Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: content, message_type: 'outgoing', sender_type: 'AgentBot',
        sender_id: @agent_inbox.agent_bot_id, private: false,
        content_attributes: { 'autonomia_agent_id' => @agent.id, ::Autonomia::Agents::Tools::EventoDaGarantia::CHAVE => @evento.marca }
                              .merge(formato).merge(cartoes)
      )
    ).perform
    ancora!(mensagem, cartoes)
  end
end
