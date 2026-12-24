# Por onde o link de "Meus seguros" sai (#4145), sempre em um toque:
# - CONVERSA: a conversa do WhatsApp em que quem toca pode escrever agora: a que está aberta na tela, senão a mais recente. Em
#   outro canal o link não sai;
# - MODELO: fora das 24 horas do WhatsApp oficial, ou sem conversa, o modelo aprovado pela Meta;
# - MEU_WHATSAPP: enquanto o modelo não está aprovado (ou a caixa não é do WhatsApp oficial), o WhatsApp de quem atende abre
#   com a mensagem pronta.
class Carteira::MeusSeguros::Caminho
  CONVERSA = :conversa
  MODELO = :modelo
  MEU_WHATSAPP = :meu_whatsapp
  CANAIS = %w[Channel::Whatsapp Channel::Api Channel::TwilioSms].freeze

  attr_reader :contato

  # aberta: o número da conversa que está na tela, ou nil.
  def initialize(contato, user:, aberta: nil)
    @contato = contato
    @user = user
    @aberta = aberta
  end

  def qual
    return CONVERSA if conversa&.can_reply?

    pronto ? MODELO : MEU_WHATSAPP
  end

  def conversa
    return @conversa if defined?(@conversa)

    @conversa = (do_whatsapp(conversas.where(display_id: @aberta)) if @aberta) || do_whatsapp(conversas)
  end

  # O modelo aprovado na caixa oficial, ou nil. Se a Meta passou o modelo para propaganda, vale a recusa do contato.
  def pronto
    return @pronto if defined?(@pronto)

    modelo = Carteira::MeusSeguros::Modelo.pronto(caixa) if caixa && @contato.phone_number.present?
    @pronto = (modelo unless modelo && Whatsapp::Templates::EnvioForaDaJanela::Regras.impedimento_do_contato(@contato, modelo[:categoria]))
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

  def conversas
    caixas = @contato.account.inboxes.where(channel_type: CANAIS)
    dela = @contato.account.conversations.where(contact_id: @contato.id, inbox_id: caixas.select(:id))
    Conversations::PermissionFilterService.new(dela, @user, @contato.account).perform.reorder(last_activity_at: :desc, id: :desc)
  end

  def do_whatsapp(lista)
    lista.includes(inbox: :channel).find { |conversa| Crm::BookingV2::MeetingClient.whatsapp_inbox?(conversa.inbox) }
  end

  # A caixa oficial da conversa, senão a primeira que quem toca atende.
  def caixa
    return @caixa if defined?(@caixa)

    minhas = @user.assigned_inboxes.where(account_id: @contato.account_id, channel_type: 'Channel::Whatsapp').includes(:channel).order(:id)
    @caixa = [conversa&.inbox, *minhas].compact.find { |inbox| Whatsapp::Templates::MetaClient.supported?(inbox) }
  end
end
