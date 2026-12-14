# Pedido de parar na resposta a uma campanha do WhatsApp (#1449): a primeira resposta do cliente depois de uma mensagem de
# campanha (modelo ou texto livre das 24 h, marcada com `campaign_id` ou `whatsapp_api_campaign_id`) vai ao modelo, e no
# "sim" o contato ganha a recusa de mensagens ativas com a origem 'campaign_reply'. Daí em diante ele sai das próximas
# campanhas, que já filtram `not_opted_out`.
#
# - Quem decide é o modelo (Crm::Ai::OptOutClassifier, o mesmo do follow-up de IA), com a saída "nao_se_aplica" e, na
#   dúvida, "nao". Nada de lista de palavras.
# - Só a primeira resposta com texto, e só se a última mensagem pública enviada antes dela for a da campanha, de até
#   WINDOW atrás. "Oi" seguido de "SAIR" avalia só o "oi"; resposta depois de alguém da equipe escrever não é à campanha.
#   A ordem é por created_at: a mensagem da campanha gravada na resposta (SentMessageRecorder#record_at_reply) leva a
#   data do envio, mas id maior. Por isso o job sai do ReplyMarkJob, depois dessa gravação, e o modelo recebe essa
#   mensagem como contexto. Essa gravação só acontece dentro da janela do ReplyMarker (72 h): na campanha do WhatsApp
#   Oficial por público sem conversa aberta no envio, a janela efetiva é essa.
# - Resposta de botão (`content_attributes.selected_option`) não passa por aqui: o botão tem o caminho dele, sem IA.
# - Mensagem sem texto, contato que já recusou (por qualquer origem) e caixa que não é WhatsApp (oficial ou API) não
#   chegam ao modelo.
# - Ligação que o cliente fez (#3637, regra do Rodrigo, 10/12/2026): passa por aqui só com o resumo pronto, e é o resumo
#   (o que o cliente quis e o que ficou combinado) que vai ao modelo como a resposta. Na caixa WAHA, o resumo fica pronto
#   minutos depois da ligação: quem chama é Waha::Ligacoes::ResumoJob (`.ligacao_resumida`). Sem resumo (o WhatsApp Oficial
#   não faz resumo da ligação; sem chave de IA; curta demais), a ligação não vai ao modelo e não conta como primeira
#   resposta, igual à foto ou ao áudio.
# - Teto de DAILY_LIMIT mensagens avaliadas por conta por dia (UTC), uma vaga por mensagem. A decisão fica guardada por
#   mensagem: rodar de novo depois de uma decisão não paga outra chamada.
# - Custo na Gestão IA pela feature FEATURE. O log leva ids e códigos, nunca o texto do cliente.
# - A recusa vale pelo número (Contacts::CampaignReplyOptOut). Quem a desfaz é a equipe, no painel do contato
#   (Contacts::OptOutsController).
class CampaignJourney::OptOutReply
  FEATURE = 'campanha_opt_out'.freeze
  WINDOW = 7.days
  DAILY_LIMIT = 500
  COUNTER_TTL = 2.days
  # Cobre as tentativas do job e o retry padrão do Sidekiq com folga.
  CLASSIFICATION_TTL = 1.day
  # A vez da primeira resposta fica com a mensagem da campanha enquanto outra resposta ainda pode chegar a ela.
  VEZ_TTL = WINDOW + 1.day
  AVALIADA = 'avaliada'.freeze
  VEZ_TENTATIVAS = 3
  CAMPAIGN_KEYS = %w[campaign_id whatsapp_api_campaign_id].freeze
  BUTTON_KEY = 'selected_option'.freeze

  def self.counter_key(account_id, day = Time.current.utc.to_date)
    "campaign_journey:opt_out_reply:#{account_id}:#{day.strftime('%Y%m%d')}"
  end

  # A ligação recebida cujo resumo acabou de ficar pronto (Waha::Ligacoes::ResumoJob). O resumo refeito muito depois
  # (a chave da OpenAI salva refaz os últimos 7 dias) não avalia a ligação velha: a mesma janela dos eventos da ligação
  # (Call::Eventos#acabou_ha_pouco?).
  def self.ligacao_resumida(call)
    linha = call.message
    return if linha.nil? || !call.incoming? || !call.acabou_ha_pouco? || !CampaignJourney::Config.enabled?

    CampaignJourney::OptOutReplyJob.perform_later(linha.id) if new(linha).applicable?
  end

  def initialize(message)
    @message = message
    @conversation = message.conversation
    @contact = @conversation&.contact
  end

  def applicable?
    candidate? && campaign_message.present? && first_reply? && !vez_de_outra?(Redis::Alfred.get(vez_key))
  end

  def perform
    return unless applicable?
    return log(:info, 'outra_resposta_ja_avaliada') unless tomar_a_vez!

    result = classify
    return log(:warn, 'limite_diario') if result.nil?

    marcar_avaliada!
    Contacts::CampaignReplyOptOut.mark!(@contact) if result[:decision] == 'sim'
    log(:info, "decisao=#{result[:decision]} motivo=#{result[:motivo]}")
  end

  private

  def candidate?
    @contact.present? && !@contact.opted_out? && whatsapp_inbox? && reply_text.present?
  end

  # O que vai ao modelo: o texto da mensagem (sem botão nem a mensagem da ligação do WhatsApp Oficial, que só diz
  # "ligação") ou o resumo pronto da ligação. nil quando não há o que avaliar.
  def reply_text
    return @reply_text if defined?(@reply_text)

    @reply_text = ligacao? ? CampaignJourney::LigacaoRecebida.texto_do_resumo(@message) : texto_da_mensagem
  end

  def texto_da_mensagem
    @message.content.presence if @message.incoming? && !@message.private? && !button_reply? && !@message.voice_call?
  end

  def ligacao?
    @ligacao = CampaignJourney::LigacaoRecebida.linha?(@message) unless defined?(@ligacao)
    @ligacao
  end

  def button_reply?
    @message.content_attributes.to_h.key?(BUTTON_KEY)
  end

  def whatsapp_inbox?
    inbox = @message.inbox
    inbox.whatsapp? || inbox.api?
  end

  # A última mensagem pública enviada antes da resposta, se for da campanha e estiver dentro da janela.
  def campaign_message
    return @campaign_message if defined?(@campaign_message)

    last = @conversation.messages.outgoing.where(private: false)
                        .where(created_at: (@message.created_at - WINDOW)...@message.created_at)
                        .reorder(created_at: :desc, id: :desc).first
    @campaign_message = last if last && campaign_marked?(last)
  end

  def campaign_marked?(message)
    attributes = message.additional_attributes.to_h
    CAMPAIGN_KEYS.any? { |key| attributes[key].present? }
  end

  # Primeira resposta com texto: foto, áudio, figurinha ou ligação sem resumo antes do texto não contam (não foram ao
  # modelo). A ligação com resumo pronto conta.
  def first_reply?
    antes = @conversation.messages.where(created_at: campaign_message.created_at..@message.created_at).where.not(id: @message.id)
    return false if antes.incoming.where.not(content: [nil, '']).where.not(content_type: :voice_call).exists?

    !CampaignJourney::LigacaoRecebida.com_resumo?(CampaignJourney::LigacaoRecebida.linhas(antes))
  end

  # A vez de ir ao modelo, uma por mensagem da campanha (#3637). A ligação só é avaliada minutos depois, quando o resumo
  # fica pronto: o texto que o cliente mandou nesse meio-tempo pode já ter ido ao modelo, e a ordem sozinha não resolve
  # (o texto que vem depois da ligação, avaliado depois do resumo pronto, e a ligação se bloqueariam um ao outro).
  # - A resposta que chega à avaliação toma a vez (`<id>`); com a decisão do modelo, a vez fica `<id>:avaliada`.
  # - A resposta mais antiga toma a vez de uma mais nova que ainda não foi avaliada (o provedor falhou e o job espera a
  #   nova tentativa): a nova tentativa da mais nova perde no first_reply?, e o pedido de parar da mais antiga não se
  #   perde. A vez já avaliada, ou de uma resposta mais antiga, não se toma.
  # - A troca é atômica (WATCH/MULTI); a nova tentativa do mesmo job reconhece a própria vez. Se outra resposta gravou a
  #   vez entre a leitura e a gravação (o EXEC volta nil), lê de novo e decide outra vez.
  def tomar_a_vez!
    VEZ_TENTATIVAS.times do
      tomou = tentar_tomar_a_vez
      return tomou unless tomou.nil?
    end
    false
  end

  # true ou false quando decidiu; nil quando a vez mudou no meio.
  def tentar_tomar_a_vez
    Redis::Alfred.with do |conn|
      conn.watch(vez_key) do
        dona = conn.get(vez_key)
        if dona_da_vez(dona) == @message.id || vez_de_outra?(dona)
          conn.unwatch
          next dona_da_vez(dona) == @message.id
        end

        conn.multi { |transaction| transaction.set(vez_key, @message.id.to_s, ex: VEZ_TTL.to_i) }.present? || nil
      end
    end
  end

  # A vez de outra resposta que esta não pode tomar: já avaliada, ou de uma resposta mais antiga.
  def vez_de_outra?(dona)
    id = dona_da_vez(dona)
    return false if id.nil? || id == @message.id

    dona.to_s.end_with?(":#{AVALIADA}") || id < @message.id
  end

  def dona_da_vez(dona)
    dona.to_s.split(':').first.presence&.to_i
  end

  # Só se a vez ainda é desta resposta: a mais antiga que a tomou no meio da avaliação fica com ela.
  def marcar_avaliada!
    Redis::Alfred.with do |conn|
      conn.watch(vez_key) do
        next conn.unwatch unless conn.get(vez_key).to_s == @message.id.to_s

        conn.multi { |transaction| transaction.set(vez_key, "#{@message.id}:#{AVALIADA}", ex: VEZ_TTL.to_i) }
      end
    end
  end

  def vez_key
    "campaign_journey:opt_out_reply:vez:#{campaign_message.id}"
  end

  # nil quando o teto do dia já foi atingido. A decisão guardada só tem os códigos do schema, nunca o texto.
  def classify
    cached = Redis::Alfred.get(message_key('decision'))
    return JSON.parse(cached, symbolize_names: true) if cached
    return unless reserve!

    classifier = Crm::Ai::OptOutClassifier.new(account: @message.account, message: @message, feature: FEATURE,
                                               previous_message: campaign_message.content.to_s, reply_text: (reply_text if ligacao?))
    result = classifier.perform
    Redis::Alfred.setex(message_key('decision'), result.to_json, CLASSIFICATION_TTL.to_i)
    result
  end

  # Uma vaga do teto por mensagem, reservada de forma atômica (SET NX): a nova tentativa do job (provedor fora, resposta
  # fora do schema) usa a mesma vaga. Sem vaga no dia, a reserva sai, para não liberar a chamada numa tentativa seguinte.
  def reserve!
    return true unless Redis::Alfred.set(message_key('reserved'), '1', nx: true, ex: CLASSIFICATION_TTL.to_i)

    key = self.class.counter_key(@message.account_id)
    count = Redis::Alfred.incr(key)
    Redis::Alfred.expire(key, COUNTER_TTL.to_i) if count == 1
    return true if count <= DAILY_LIMIT

    Redis::Alfred.delete(message_key('reserved'))
    false
  end

  def message_key(kind)
    "campaign_journey:opt_out_reply:#{kind}:#{@message.id}"
  end

  def log(level, details)
    Rails.logger.public_send(
      level,
      "[campaign_journey][opt_out_reply] account=#{@message.account_id} conversation=#{@conversation.id} message=#{@message.id} #{details}"
    )
  end
end
