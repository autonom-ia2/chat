# A mensagem de boas-vindas de quem chega por uma porta de entrada do Direct (#4012).
#
# - Sai antes da resposta do agente, no lugar da saudação da caixa: nunca as duas (MessageTemplates::HookExecutionService).
# - É uma mensagem automática do canal, como a saudação: o agente a vê na conversa e não cumprimenta de novo.
# - Uma por pessoa a cada 24 horas. Com alguém da equipe conversando, ou com quem a conta marcou como pessoa próxima, não sai.
class Instagram::Portas::BoasVindas
  MARCA = Instagram::Portas::Chegada::MARCA
  INTERVALO = 24.hours
  # Os idiomas que têm o texto pronto.
  IDIOMAS = %w[en pt_BR].freeze
  EQUIPE = Autonomia::Agents::Operate::PessoaDaEquipe

  # Da mensagem que a pessoa mandou. true quando a porta cuida da saudação; false quando a mensagem não veio por uma porta ou
  # a boas-vindas não pôde sair, e vale a saudação da caixa.
  def self.da_mensagem!(message)
    porta_id = message.additional_attributes.to_h[MARCA]
    return false unless porta_id && message.incoming?

    porta = Instagram::Porta.find_by(id: porta_id, inbox_id: message.inbox_id)
    return false if porta.nil?

    contar!(porta, message)
    new(porta, message.conversation).mandar!
  end

  # Pessoas, e não vezes: quem volta pelo link não conta de novo.
  def self.contar!(porta, message)
    antes = Message.incoming.where(sender: message.sender, inbox_id: porta.inbox_id).where.not(id: message.id)
                   .exists?(['additional_attributes ->> ? = ?', MARCA, porta.id.to_s])
    # Direto no banco: duas pessoas chegando juntas contam duas.
    Instagram::Porta.update_counters(porta.id, chegadas_count: 1) unless antes # rubocop:disable Rails/SkipsModelValidations
  end
  private_class_method :contar!

  # As mensagens automáticas, menos as boas-vindas: a que saiu no clique não cala o aviso de fora do horário da mensagem.
  def self.tirar(mensagens)
    mensagens.where('messages.additional_attributes ->> ? IS NULL', MARCA)
  end

  # As prontas, no idioma da conta. O texto que o dono não mudou acompanha quem responde agora.
  def self.pronta(inbox, quem = Instagram::Portas::QuemResponde.new(inbox))
    prontas(inbox.account.locale).fetch(quem.nome ? :agente : :equipe)
  end

  def self.prontas(idioma)
    I18n.with_locale(idioma) { I18n.t('instagram_portas.boas_vindas') }
  end

  # Em qualquer idioma: a conta pode ter mudado o dela depois.
  def self.pronta?(texto)
    IDIOMAS.any? { |idioma| prontas(idioma).value?(texto) }
  end

  def self.texto(porta, quem = Instagram::Portas::QuemResponde.new(porta.inbox))
    pronta?(porta.mensagem) ? pronta(porta.inbox, quem) : porta.mensagem
  end

  def initialize(porta, conversation)
    @porta = porta
    @conversation = Conversation.find(conversation.id)
  end

  # Com a conversa travada: o clique e a mensagem da pessoa podem chegar juntos, e só um manda.
  def mandar!
    return false unless @porta.ligada? && Instagram::Portas::Perguntas.ligada?(@porta.account)

    @conversation.with_lock { criar unless recebeu_ha_pouco? || equipe_conversando? || pessoa_proxima? }
    true
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @porta.account).capture_exception
    false
  end

  private

  def criar
    @conversation.messages.create!(
      account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, message_type: :template,
      content: self.class.texto(@porta), additional_attributes: { MARCA => @porta.id }
    )
  end

  # Na conversa de agora ou na que acabou de ser encerrada.
  def recebeu_ha_pouco?
    da_pessoa = Conversation.where(contact_inbox_id: @conversation.contact_inbox_id).select(:id)
    Message.template.where(conversation_id: da_pessoa, created_at: INTERVALO.ago..).where.not(status: :failed)
           .exists?(['additional_attributes ->> ? IS NOT NULL', MARCA])
  end

  # Pela plataforma ou pelo celular.
  def equipe_conversando?
    @conversation.messages.outgoing.where(private: false, created_at: INTERVALO.ago..).any? do |message|
      EQUIPE.da_pessoa?(message) || (EQUIPE.eco_do_celular?(message) && !EQUIPE.envio_automatico?(message))
    end
  end

  def pessoa_proxima?
    Contacts::Ficha.de(@conversation.contact, inbox: @conversation.inbox).proxima?
  end
end
