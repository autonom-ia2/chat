# Por onde o link de "Meus seguros" sai (#4145), sempre em um toque:
# - CONVERSA: a conversa mais recente em que quem toca pode escrever agora;
# - MODELO: fora das 24 horas do WhatsApp oficial, ou sem conversa, o modelo aprovado pela Meta;
# - MEU_WHATSAPP: enquanto o modelo não está aprovado (ou a caixa não é do WhatsApp oficial), o WhatsApp de quem atende abre
#   com a mensagem pronta.
class Carteira::MeusSeguros::Caminho
  CONVERSA = :conversa
  MODELO = :modelo
  MEU_WHATSAPP = :meu_whatsapp

  attr_reader :contato

  def initialize(contato, user:)
    @contato = contato
    @user = user
  end

  def qual
    return CONVERSA if conversa&.can_reply?

    pronto ? MODELO : MEU_WHATSAPP
  end

  def conversa
    return @conversa if defined?(@conversa)

    dela = @contato.account.conversations.where(contact_id: @contato.id)
    @conversa = Conversations::PermissionFilterService.new(dela, @user, @contato.account).perform.reorder(last_activity_at: :desc, id: :desc).first
  end

  # O modelo aprovado na caixa oficial, ou nil.
  def pronto
    return @pronto if defined?(@pronto)

    @pronto = (Carteira::MeusSeguros::Modelo.pronto(caixa) if caixa && @contato.phone_number.present?)
  end

  # Fora das 24 horas a mensagem vai na conversa que já existe naquela caixa; sem ela, abre uma.
  def conversa_do_modelo
    return conversa if conversa&.inbox_id == caixa.id

    vinculo = ContactInbox.find_by(contact_id: @contato.id, inbox_id: caixa.id) ||
              ContactInboxBuilder.new(contact: @contato, inbox: caixa, source_id: nil).perform
    vinculo.conversations.where(status: %i[open pending]).order(:id).last ||
      ConversationBuilder.new(params: ActionController::Parameters.new(status: 'open'), contact_inbox: vinculo).perform
  end

  private

  # A caixa oficial da conversa, senão a primeira que quem toca atende.
  def caixa
    return @caixa if defined?(@caixa)

    minhas = @user.assigned_inboxes.where(account_id: @contato.account_id, channel_type: 'Channel::Whatsapp').includes(:channel).order(:id)
    @caixa = [conversa&.inbox, *minhas].compact.find { |inbox| Whatsapp::Templates::MetaClient.supported?(inbox) }
  end
end
