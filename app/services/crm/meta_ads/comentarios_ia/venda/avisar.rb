# Vender na conversa (#4010): avisa a equipe de que alguém quer comprar, ou perguntou um preço que a atendente não sabe, e de que o
# Direct parou. O sino é criado para cada pessoa que recebe (QuemRecebe), com ou sem aparelho, e o navegador inscrito toca na hora.
#
# `alerted_at` só é gravado quando um navegador aceitou o aviso. Sem isso, a atendente pede o WhatsApp no turno seguinte. Aceito não
# prova que tocou: é o que o serviço de push responde. O aplicativo (FCM) também recebe, mas não conta: ninguém confirma a entrega.
class Crm::MetaAds::ComentariosIa::Venda::Avisar
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  # sale: o interesse. caso: 'wants' ou 'price'. -> em quantos navegadores o aviso foi aceito.
  def self.interesse(sale, caso)
    message = caso == 'price' ? sale.price_message : sale.wants_message
    return 0 if message.nil?

    aceitos = da_mensagem(message, caso)
    sale.with_lock { sale.update!(alerted_at: Time.current) if sale.wants_at || sale.price_asked_at } if aceitos.positive?
    aceitos
  end

  # Só pela mensagem dela, também quando não se sabe de qual produto ela fala (SemRespostaJob): nada é guardado na venda.
  def self.da_mensagem(message, caso)
    conversation = message.conversation
    return 0 if conversation.contact.blocked?

    pessoas = VENDA::QuemRecebe.new(account: conversation.account, conversation: conversation).pessoas(caso)
    new(conversation.account, pessoas).call(notification_type: 'venda_no_direct', primary_actor: conversation, secondary_actor: message,
                                            meta: { 'caso' => caso })
  end

  # quem_fez: o id de quem tirou ou parou a atendente. Essa pessoa já sabe.
  def self.direct_parado(inbox, quem_fez: nil)
    pessoas = VENDA::QuemRecebe.new(account: inbox.account).pessoas('direct_stopped').reject { |user| user.id == quem_fez }
    new(inbox.account, pessoas).call(notification_type: 'direct_parado', primary_actor: inbox.channel)
  end

  def initialize(account, pessoas)
    @account = account
    @pessoas = pessoas
  end

  # O texto sai no idioma da conta. Uma pessoa que falha não para as outras.
  def call(**aviso)
    I18n.with_locale(LOCALE_PREFERENCE_ALIASES.fetch(@account.locale.to_s, @account.locale.to_s)) do
      @pessoas.sum { |user| avisar(user, aviso) }
    end
  end

  private

  def avisar(user, aviso)
    notification = criar(user, aviso)
    notification ? Notification::PushNotificationService.new(notification: notification).perform : 0
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
    0
  end

  # O job refeito não repete o sino nem o toque da mesma mensagem.
  def criar(user, aviso)
    user.with_lock do
      next if aviso[:secondary_actor] && user.notifications.exists?(aviso.except(:meta).merge(account: @account))

      user.notifications.create!(account: @account, **aviso)
    end
  end
end
