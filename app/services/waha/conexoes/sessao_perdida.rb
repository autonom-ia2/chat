# A caixa cuja sessão não existe mais no motor (#3390). Desfazer o login e reiniciar respondem 404, e só fazer a sessão de novo
# traz o QR Code. É o mesmo caminho da criação (Waha::InboxProvisioner), com a mesma caixa, as mesmas conversas e os mesmos ids.
# Só acontece quando alguém pede pela tela: quem gerencia a caixa, quem a recebeu por convite ou o membro que pode reconectar (#3407).
#
# Com outra caixa da conta na mesma sessão, não refaz: o motor só aceita um conector por sessão, e a outra pareceria conectada sem
# receber nem enviar.
class Waha::Conexoes::SessaoPerdida
  # Tentar de novo não resolve: a tela diz para pedir ajuda.
  SEM_JEITO = %w[invalid_phone phone_in_use_elsewhere].freeze
  # Outro toque já está refazendo a caixa: a tela acompanha (#3407).
  OCUPADA = 'rebuild_in_progress'.freeze
  # Os códigos do provisionador que vêm de uma falha do motor. Só neles o erro do motor segue: quem chama `refazer!` está tratando o
  # 404 da sessão sumida, e o Ruby põe esse 404 como causa de qualquer erro levantado ali.
  DO_MOTOR = %w[engine_unavailable remote_setup_failed].freeze

  # Recusa do próprio painel ao refazer (a trava, a integração sem configuração): o motor não entrou nisso.
  class NaoRefeita < Waha::Client::Error
    def initialize(message)
      super(message, status: 409)
    end
  end

  def self.ocupada?(erro)
    erro.is_a?(NaoRefeita) && erro.message == OCUPADA
  end

  def initialize(inbox, client:)
    @inbox = inbox
    @client = client
  end

  def refazer!(user)
    raise Waha::InboxProvisioner::Error, 'phone_in_use_elsewhere' if Waha::Conexoes::MesmaSessao.outras(@inbox).exists?

    # O nome gravado na caixa, como está (#3407 E5): caixa migrada pode ter um nome que não é número.
    Waha::InboxProvisioner.new(account: conta, session_name: atributos['session'], api_access_token: token(user), client: @client)
                          .rebuild!(@inbox)
  rescue Waha::InboxProvisioner::Error => e
    raise Waha::Conexoes::SessaoDaCaixa::NaoConfere, e.message if SEM_JEITO.include?(e.message)
    # O motor falhou: o erro dele segue, com o status, para a tela saber se ele estava fora.
    raise e.cause, cause: nil if DO_MOTOR.include?(e.message) && e.cause.is_a?(Waha::Client::Error)

    raise NaoRefeita, e.message
  end

  private

  def conta
    @inbox.account
  end

  def atributos
    @inbox.channel.additional_attributes.to_h
  end

  # O token é sempre o de um administrador: com o de quem só gerencia caixas, o painel recusa parte do que o conector grava.
  def token(user)
    dono = dono_do_conector(user)
    (dono.access_token || dono.create_access_token).token
  end

  # O dono que já era, se ainda administra a conta. Senão, quem pediu. Senão, o administrador mais antigo.
  def dono_do_conector(user)
    administradores = conta.administrators
    administradores.find_by(id: atributos[Waha::RichNative::Inbound::OWNER_KEY]) || administradores.find_by(id: user.id) ||
      conta.account_users.human.administrator.order(:id).first&.user || user
  end
end
