# "Pedir ajuda" quando o número está numa caixa de outra conta ou em outro sistema (#3407 frente D): só a nossa equipe libera, e
# o próprio sistema a avisa por e-mail, com a conta, a caixa, o número e o caso. A pessoa não precisa explicar nada.
#
# O endereço é de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL): sem ele, ou sem o envio de e-mail configurado, a tela abre
# a Central de Ajuda. Um aviso por conta, número e caso a cada LEMBRA_POR: tocar de novo, ou reabrir a tela, não manda outro.
class Waha::Conexoes::PedidoDeAjuda
  ENDERECO = 'WHATSAPP_CONNECTION_HELP_EMAIL'.freeze
  CASOS = %w[other_account outside].freeze
  LEMBRA_POR = 24.hours

  def self.configurado?
    ENV.fetch(ENDERECO, nil).present? && (ENV.fetch('SMTP_ADDRESS', nil).present? || Rails.env.development?)
  end

  def self.enviado?(account, numero, caso)
    CASOS.include?(caso) && Redis::Alfred.exists?(chave(account, numero, caso))
  end

  def self.chave(account, numero, caso)
    "waha:pedido_de_ajuda:#{account.id}:#{numero.to_s.delete('^0-9')}:#{caso}"
  end

  # `inbox`: a caixa da tela de conexão. Na criação ainda não há caixa.
  def initialize(account:, user:, caso:, numero:, inbox: nil)
    @account = account
    @user = user
    @caso = caso.to_s
    @numero = numero.to_s.delete('^0-9')
    @inbox = inbox
  end

  def valido?
    CASOS.include?(@caso) && @numero.present?
  end

  # :sent, :already_sent, :not_configured ou :failed. Quando falha, o próximo toque tenta de novo.
  def enviar!
    return :not_configured unless self.class.configurado?
    return :already_sent unless Redis::Alfred.set(chave, @user.id, nx: true, ex: LEMBRA_POR.to_i)

    entregar!
  end

  private

  def chave
    self.class.chave(@account, @numero, @caso)
  end

  # O e-mail sai na hora, para a tela saber se deu. O mailer zera o Current ao montar a mensagem: ele volta como estava, porque o
  # pedido da tela continua depois daqui.
  def entregar!
    Current.set(**Current.attributes) do
      Waha::PedidoDeAjudaMailer.with(account: @account).pedido(user: @user, caso: @caso, numero: @numero, inbox: @inbox).deliver_now
    end
    :sent
  rescue StandardError => e
    Redis::Alfred.delete(chave)
    Rails.logger.error("[Waha] help request not sent account=#{@account.id} case=#{@caso}: #{e.class}")
    :failed
  end
end
