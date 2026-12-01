# #3298 — Decide se o retorno automático sai em texto ou em mensagem de voz.
#
# Áudio só quando tudo isto vale: a janela de conversa está aberta (fora dela, no WhatsApp oficial, só modelo
# aprovado, que é texto); o canal é o WhatsApp oficial (Cloud), o único em que a mensagem de voz está comprovada
# (o conector da WhatsApp API é externo; até confirmar que ele manda como voz, vai texto); ninguém da equipe é
# responsável pela conversa nem ela está à espera de alguém; quem respondeu por último do nosso lado foi um agente
# de IA que está atendendo (a voz de IA não pode falar no lugar de uma pessoa); a conta tem a própria chave de IA
# (#3204: conta de cliente nunca usa a chave da plataforma); e o texto não tem link (link falado não serve) nem
# passa de VOICE_MAX_CHARS (áudio longo ninguém escuta).
#
# Na escolha "do jeito do cliente", olha as últimas mensagens DO CLIENTE: áudio quando a última foi áudio gravado ou
# quando pelo menos metade foi. É contagem de tipo de anexo, sem ler o que a pessoa escreveu. Um em cada
# COMPARISON_SHARE cards desses casos fica em texto, para comparar a resposta dos dois formatos (A/B interno).
class Crm::FollowUps::DeliveryFormat
  Decision = Struct.new(:format, :reason, :agent, :credential, keyword_init: true) do
    def audio?
      format == 'audio'
    end
  end

  RECENT_INCOMING = 10
  RECENT_OUTGOING = 20
  COMPARISON_SHARE = 10
  VOICE_MAX_CHARS = 600
  # Sem regex: marcas de endereço que a voz leria em voz alta. Na dúvida vai texto, que é o jeito seguro.
  LINK_MARKS = %w[http:// https:// www. wa.me/ bit.ly/ t.me/ .com .br].freeze

  def initialize(follow_up:, setting:, session_open:, body:)
    @follow_up = follow_up
    @conversation = follow_up.conversation
    @setting = setting.to_s
    @session_open = session_open
    @body = body.to_s
  end

  def decide
    blocked = message_block_reason || conversation_block_reason
    return text(blocked) if blocked

    last = last_reply
    return text('sem_resposta_nossa') if last.blank?

    agent = conducting_agent(last)
    return text('pessoa_na_conversa') if agent.blank?

    decide_for(agent)
  rescue StandardError => e
    Rails.logger.warn("[crm][follow_up] delivery_format_failed follow_up=#{@follow_up.id} error_type=#{e.class.name}")
    text('erro_na_decisao')
  end

  private

  # Motivos que não dependem de quem conduz a conversa.
  def message_block_reason
    return 'escolha_texto' if @setting == 'texto'
    return 'fora_da_janela' unless @session_open
    return 'canal_sem_voz' unless voice_channel?
    return 'tem_link' if link?

    'texto_longo' if @body.length > VOICE_MAX_CHARS
  end

  def conversation_block_reason
    'pessoa_na_conversa' if @conversation.assignee_id.present? || @conversation.bot_handoff_waiting?
  end

  def decide_for(agent)
    credential = own_credential
    return text('sem_chave_da_conta') if credential.blank?
    return audio(agent, credential, 'escolha_audio') if @setting == 'audio'
    return text('cliente_escreve') unless customer_talks_by_voice?
    return text('comparacao') if comparison_group?

    audio(agent, credential, 'cliente_fala_por_audio')
  end

  def voice_channel?
    channel = @conversation&.inbox&.channel
    channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'
  end

  def link?
    texto = @body.downcase
    LINK_MARKS.any? { |mark| texto.include?(mark) }
  end

  # A última mensagem pública nossa que NÃO é retorno automático diz quem conduzia a conversa.
  def last_reply
    recent_outgoing.find { |message| message.content_attributes.to_h['crm_follow_up_id'].blank? }
  end

  # Agente de IA atendendo: AgentBot com a marca do agente (Operate::Responder). Pessoa, ou agente parado: nil.
  def conducting_agent(last)
    return if last.sender_type != 'AgentBot'

    agent_id = last.content_attributes.to_h['autonomia_agent_id']
    return if agent_id.blank?

    agent = Autonomia::Agents::Agent.find_by(id: agent_id, account_id: @conversation.account_id)
    agent if agent&.operating?
  end

  # Só a chave de IA da própria conta (#3204); a da plataforma não conta.
  def own_credential
    credential = Crm::Ai::CredentialResolver.new(account: @conversation.account).resolve
    credential if credential&.dig(:source) == :hook
  end

  def recent_outgoing
    @conversation.messages.outgoing.where(private: false).reorder(created_at: :desc, id: :desc).limit(RECENT_OUTGOING).to_a
  end

  def customer_talks_by_voice?
    incoming = @conversation.messages.incoming.reorder(created_at: :desc, id: :desc).limit(RECENT_INCOMING).includes(:attachments).to_a
    return false if incoming.empty?

    voice = incoming.map { |message| message.attachments.any? { |attachment| recorded_voice?(attachment) } }
    voice.first || voice.count(true) * 2 >= voice.size
  end

  # Arquivo de áudio (não gravado na hora; o conector marca is_voice_message false, #1709) não é a pessoa falando.
  def recorded_voice?(attachment)
    attachment.audio? && attachment.meta.to_h['is_voice_message'] != false
  end

  def comparison_group?
    (@follow_up.card_id % COMPARISON_SHARE).zero?
  end

  def text(reason)
    Decision.new(format: 'texto', reason: reason)
  end

  def audio(agent, credential, reason)
    Decision.new(format: 'audio', reason: reason, agent: agent, credential: credential)
  end
end
