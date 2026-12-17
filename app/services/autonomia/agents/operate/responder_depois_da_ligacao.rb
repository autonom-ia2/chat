# O TURNO DE DEPOIS DA LIGAÇÃO COM A AGENTE DE VOZ (#3606 C1/C4): o agente de texto fala por escrito com o cliente
# quando a ligação termina. É o turno de evento (`ResponderAoEvento`: a nota do sistema no lugar da pergunta, uma
# mensagem só, sem a porta de engajamento, o silêncio como falha que o job trata), com cinco diferenças:
#
#   1. O evento é a ligação (`Voz::DepoisDaLigacao`), sem execução. O contexto de entrega leva a marca dela
#      (`Delivery#marca_do_evento`) e continua sendo turno de evento: nenhuma ferramenta abre execução nova nele.
#   2. As mensagens do cliente que o texto segurou durante a ligação são a rajada deste turno: a mídia delas entra como
#      no turno do cliente (imagem, transcrição, PDF), pelo mesmo leitor, que reusa a leitura guardada.
#   3. A fala grava a marca da ligação (`DepoisDaLigacao::CHAVE`) e responde a última mensagem segurada
#      (`autonomia_reply_to_message_id`): um turno do cliente para ela que chegue atrasado acha a resposta e não fala.
#   4. A ligação já está na memória do turno (LinhaDoTempo), com as últimas falas e o combinado.
#   5. Se o turno normal do cliente respondeu as pendentes enquanto este pensava, e não há combinado nem queda, ele não
#      posta (`already_replied?`).
class Autonomia::Agents::Operate::ResponderDepoisDaLigacao < Autonomia::Agents::Operate::ResponderAoEvento
  private

  # O que chegou durante a ligação são mensagens do cliente: pedido novo, como no turno dele. O evento daqui não tem
  # execução, e o agente pausado ou bloqueado não fala (#3719, decisão 16).
  def iniciado_em
    nil
  end

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca)
  end

  def current_turn_incoming
    @evento.pendentes
  end

  # Na hora de postar: a marca da ligação, ou as pendentes que o turno normal do cliente respondeu enquanto este pensava
  # (sem combinado e sem queda, não sobra o que dizer). Não posta por cima.
  def already_replied?
    super || @evento.respondidas?(@conversation)
  end

  def media
    @media ||= if @evento.pendentes.any? && ::Autonomia::Agents::Config.operate_media_enabled?(@agent)
                 lida = ::Autonomia::Agents::Operate::MessageMedia.new(messages: @evento.pendentes, agent: @agent).extract
                 ::Autonomia::Agents::Contratados::PdfSemLeitura.completar(lida, agent: @agent, messages: @evento.pendentes)
               else
                 ::Autonomia::Agents::Operate::MessageMedia::EMPTY
               end
  end

  def query
    [@evento.nota_do_sistema, *transcritos].join("\n")
  end

  # A busca na base procura o que o cliente escreveu durante a ligação (e o áudio transcrito), não o aviso do sistema.
  # Sem mensagem segurada (só o combinado ou a queda), a busca segue com o aviso.
  def pergunta_da_busca(question)
    escrito = [*@evento.pendentes.map { |message| message.content.to_s.strip }, *transcritos].compact_blank
    escrito.any? ? escrito.join("\n") : question
  end

  def transcritos
    media.transcripts.map { |texto| "#{AUDIO_TRANSCRITO}#{texto}" }
  end

  def post_reply!(text, interacao = nil, cartoes: {})
    content, formato = com_interacao(text, interacao)
    mensagem = Messages::MessageBuilder.new(
      nil, @conversation,
      ActionController::Parameters.new(
        content: content, message_type: 'outgoing', sender_type: 'AgentBot',
        sender_id: @agent_inbox.agent_bot_id, private: false,
        content_attributes: { 'autonomia_agent_id' => @agent.id, ::Autonomia::Agents::Voz::DepoisDaLigacao::CHAVE => @evento.marca,
                              'autonomia_reply_to_message_id' => @evento.pendentes.last&.id }.compact
                              .merge(formato).merge(cartoes)
      )
    ).perform
    ancora!(mensagem, cartoes)
  end
end
