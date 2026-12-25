# O Guia manda o "oi" pela pessoa que não tem outro celular (#4087). Sai de uma caixa nossa, escolhida por
# `GUIA_OI_INBOX_ID` em cada instalação. Sem ela, a tela oferece pedir o "oi" a alguém, com o link pronto.
class Onboarding::Resposta::OiDoGuia
  # Dois toques seguidos são o mesmo pedido. Menos que os 40 segundos que a tela espera pelo "oi": quem viu que ele não
  # chegou, conferiu o endereço e pediu de novo recebe outro.
  INTERVALO = 30.seconds

  def self.caixa
    id = ENV.fetch('GUIA_OI_INBOX_ID', nil).presence
    Inbox.find_by(id: id) if id
  end

  def initialize(account:, inbox:, numero:, texto:)
    @account = account
    @inbox = inbox
    @numero = numero
    @texto = texto
  end

  # -> mandou? (ou já tinha mandado agora há pouco)
  def perform
    caixa = self.class.caixa
    return false if caixa.nil? || caixa.id == @inbox.id
    return true unless Redis::Alfred.set("onboarding:oi_do_guia:#{@inbox.id}", 1, nx: true, ex: INTERVALO.to_i)

    mandar(caixa)
    true
  end

  private

  def mandar(caixa)
    contato = ContactInboxWithContactBuilder.new(inbox: caixa, contact_attributes: { name: @account.name, phone_number: @numero }).perform.contact
    conversa = Autonomia::Automacao::ConversaNova.existente(caixa, contato) || Autonomia::Automacao::ConversaNova.abrir(caixa, contato)
    Autonomia::LiteralMessageBuilder.new(nil, conversa, ActionController::Parameters.new(content: @texto, message_type: 'outgoing'),
                                         literal_content: true).perform
  end
end
