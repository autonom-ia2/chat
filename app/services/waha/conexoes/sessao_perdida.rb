# A caixa cuja sessão não existe mais no motor (#3390). Desfazer o login e reiniciar respondem 404, e só fazer a sessão de novo
# traz o QR Code. É o mesmo caminho da criação (Waha::InboxProvisioner), com a mesma caixa, as mesmas conversas e os mesmos ids.
# Só acontece quando alguém que gerencia a caixa pede.
class Waha::Conexoes::SessaoPerdida
  # Tentar de novo não resolve: a tela diz para pedir ajuda.
  SEM_JEITO = %w[invalid_phone phone_in_use_elsewhere].freeze

  def initialize(inbox, client:)
    @inbox = inbox
    @client = client
  end

  def refazer!(user)
    Waha::InboxProvisioner.new(account: @inbox.account, phone: sessao, api_access_token: token(user), client: @client).rebuild!(@inbox)
  rescue Waha::InboxProvisioner::Error => e
    raise Waha::Conexoes::SessaoDaCaixa::NaoConfere, e.message if SEM_JEITO.include?(e.message)

    raise Waha::Client::Error, e.message
  end

  private

  def sessao
    atributos['session']
  end

  def atributos
    @inbox.channel.additional_attributes.to_h
  end

  # O conector continua com o token de quem já era o dono, se ainda administra a conta. Senão, com o de quem pediu.
  def token(user)
    dono = @inbox.account.administrators.find_by(id: atributos[Waha::RichNative::Inbound::OWNER_KEY]) || user
    (dono.access_token || dono.create_access_token).token
  end
end
