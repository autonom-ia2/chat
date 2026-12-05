# "Pedir ajuda" quando o número está numa caixa de outra conta ou em outro sistema (#3407 frente D): só a nossa equipe libera, e
# o próprio sistema a avisa por e-mail, com a conta, a caixa, o número e o caso. A pessoa não precisa explicar nada.
#
# O endereço é de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL): sem ele, ou sem o envio de e-mail configurado, a tela abre
# a Central de Ajuda. Um aviso por conta, número e caso a cada LEMBRA_POR: tocar de novo, ou reabrir a tela, não manda outro.
# O caso é conferido no motor antes de mandar: o pedido da tela não escolhe o número nem o caso à toa, e cada conta manda no
# máximo POR_HORA avisos por hora.
class Waha::Conexoes::PedidoDeAjuda
  ENDERECO = 'WHATSAPP_CONNECTION_HELP_EMAIL'.freeze
  CASOS = %w[other_account outside].freeze
  LEMBRA_POR = 24.hours
  POR_HORA = 5
  # O e-mail sai no meio do pedido da tela: o SMTP lento não segura a linha do servidor.
  PRAZO_DO_SMTP = { open_timeout: 5, read_timeout: 10 }.freeze
  CURRENT = %i[user account account_user executed_by contact suppress_contact_events inbox].freeze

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

  # :sent, :already_sent, :not_configured, :limit_reached, :not_this_case ou :failed. Quando falha, o próximo toque tenta de novo.
  # Motor sem resposta na conferência levanta Waha::Client::Error: a tela tenta de novo.
  def enviar!
    recusa = sem_envio
    return recusa if recusa
    return :already_sent unless Redis::Alfred.set(chave, @user.id, nx: true, ex: LEMBRA_POR.to_i)

    entregar!
  end

  private

  def sem_envio
    return :not_this_case unless CASOS.include?(@caso) && @numero.present?
    return :not_configured unless self.class.configurado?
    return :already_sent if self.class.enviado?(@account, @numero, @caso)
    return :not_this_case unless caso_no_motor == @caso

    :limit_reached unless dentro_do_limite?
  end

  def client
    @client ||= Waha::Client.new
  end

  def chave
    self.class.chave(@account, @numero, @caso)
  end

  # De quem é o número agora, pelo que o motor diz: outra conta (uma caixa dela tem o número, ou o conector é de uma caixa viva
  # dela) ou fora (a sessão existe e não tem conector de caixa deste painel que se prove viva).
  def caso_no_motor
    return 'other_account' if caixa_de_outra_conta?
    return if sessao_no_motor.nil?

    dono = Waha::Conexoes::DonoDoNumero.new(@numero, account: @account).dono(client.list_apps(@numero), menos: @inbox)
    { outra_conta: 'other_account', fora: 'outside', livre: 'outside' }[dono.caso]
  end

  def caixa_de_outra_conta?
    Channel::Api.joins(:inbox).where.not(account_id: @account.id)
                .where("channel_api.additional_attributes ->> 'provider' = 'waha'")
                .exists?(["channel_api.additional_attributes ->> 'session' = ?", @numero])
  end

  def sessao_no_motor
    client.get_session(@numero)
  rescue Waha::Client::NotFound
    nil
  end

  def dentro_do_limite?
    contador = "waha:pedido_de_ajuda:hora:#{@account.id}"
    total = Redis::Alfred.incr(contador)
    Redis::Alfred.expire(contador, 1.hour.to_i) if total == 1
    total <= POR_HORA
  end

  # O e-mail sai na hora, para a tela saber se deu. O mailer zera o Current ao montar a mensagem: ele volta como estava, porque o
  # pedido da tela continua depois daqui.
  def entregar!
    atual = CURRENT.index_with { |nome| Current.public_send(nome) }
    Waha::PedidoDeAjudaMailer.with(account: @account).pedido(user: @user, caso: @caso, numero: @numero, inbox: @inbox).deliver_now
    :sent
  rescue StandardError => e
    Redis::Alfred.delete(chave)
    Rails.logger.error("[Waha] help request not sent account=#{@account.id} case=#{@caso}: #{e.class}")
    :failed
  ensure
    atual&.each { |nome, valor| Current.public_send(:"#{nome}=", valor) }
  end
end
