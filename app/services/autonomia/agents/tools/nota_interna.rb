# A NOTA INTERNA QUE A FERRAMENTA DEIXA PARA A EQUIPE NO FECHO DA EXECUÇÃO (chat#612, 23/09/2026).
#
# O texto vem da ferramenta (`Native::Base#nota_da_equipe`) e é para quem atende: vai como mensagem PRIVADA, que o
# cliente não recebe. Nenhum modelo a lê: o histórico da Lia e o do CRM são só de mensagens públicas, e a memória da
# conversa (LinhaDoTempo, #3606) lê só as notas escritas por pessoas e as do encaminhamento.
#
# UMA NOTA POR EXECUÇÃO: a mensagem carrega o id da execução (`CHAVE`), e a conferência é feita sob o lock da
# conversa. O retry do motor e o varredor não a duplicam. Uma nota posterior ao fecho (o desfecho do PDF tardio,
# #3478) leva uma `marca` própria, "<id>:<assunto>", e é única do mesmo jeito.
class Autonomia::Agents::Tools::NotaInterna
  CHAVE = 'autonomia_nota_interna'.freeze

  # -> a nota criada, ou nil (sem texto, sem conversa, ou já postada).
  def self.postar(run, texto, marca: run.id.to_s)
    conversation = run.conversation
    return if texto.blank? || conversation.blank?

    nota = nil
    conversation.with_lock { nota = criar(run, conversation, texto, marca) unless postada?(conversation, marca) }
    Rails.logger.info("[autonomia][tool] nota interna run=#{run.id}") if nota
    nota
  end

  # O `content_attributes` é `store` (texto serializado numa coluna json): `->>` não o lê. O `LIKE` é a peneira barata,
  # e quem decide é a comparação exata do atributo, como em `Evento#mensagem`.
  def self.postada?(conversation, marca)
    conversation.messages.where(private: true).where('content_attributes::text LIKE ?', "%#{CHAVE}%")
                .any? { |message| message.content_attributes.to_h[CHAVE].to_s == marca }
  end

  def self.criar(run, conversation, texto, marca)
    Messages::MessageBuilder.new(
      nil, conversation,
      ActionController::Parameters.new(
        content: texto, message_type: 'outgoing', private: true,
        sender_type: 'AgentBot', sender_id: run.agent_inbox&.agent_bot_id,
        content_attributes: { 'autonomia_agent_id' => run.autonomia_agent_id, CHAVE => marca }
      )
    ).perform
  end

  private_class_method :postada?, :criar
end
