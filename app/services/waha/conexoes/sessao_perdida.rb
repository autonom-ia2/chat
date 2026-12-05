# A caixa cuja sessão não existe mais no motor (#3390). Desfazer o login e reiniciar respondem 404, e só fazer a sessão de novo
# traz o QR Code. É o mesmo caminho da criação (Waha::InboxProvisioner), com a mesma caixa, as mesmas conversas e os mesmos ids.
# Só acontece quando alguém pede pela tela: quem gerencia a caixa, quem a recebeu por convite ou o membro que pode reconectar (#3407).
#
# Com outra caixa da conta na mesma sessão, não refaz: o motor só aceita um conector por sessão, e a outra pareceria conectada sem
# receber nem enviar.
class Waha::Conexoes::SessaoPerdida
  # Tentar de novo não resolve: a tela diz de quem é o número e o passo (#3407 frente D).
  SEM_JEITO = { 'invalid_phone' => nil, 'phone_in_another_account' => 'other_account', 'phone_in_use_outside' => 'outside' }.freeze
  # Outro toque já está refazendo a caixa: a tela acompanha (#3407).
  OCUPADA = 'rebuild_in_progress'.freeze
  NaoConfere = Waha::Conexoes::SessaoDaCaixa::NaoConfere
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
    irma = Waha::Conexoes::MesmaSessao.outras(@inbox).first
    recusar_pela!(irma) if irma

    pelo_provisionador { provisionador(user).rebuild!(@inbox) }
  end

  # A sessão sobrou de uma caixa que não existe mais (#3407 frente D): o lado remoto desta caixa toma o lugar dela, sem a pessoa
  # precisar fazer nada.
  def reaproveitar!(user)
    pelo_provisionador { provisionador(user).reaproveitar!(@inbox) }
  end

  private

  def recusar_pela!(irma)
    raise NaoConfere.new(motivo: 'same_account', outra: irma) if irma.account_id == @inbox.account_id

    raise NaoConfere.new(motivo: 'other_account')
  end

  # O nome gravado na caixa, como está (#3407 E5): caixa migrada pode ter um nome que não é número.
  def provisionador(user)
    Waha::InboxProvisioner.new(account: conta, session_name: atributos['session'], api_access_token: token(user), client: @client)
  end

  def pelo_provisionador
    yield
  rescue Waha::InboxProvisioner::Error => e
    raise NaoConfere.new(e.message, motivo: SEM_JEITO[e.message]) if SEM_JEITO.key?(e.message)
    # O motor falhou: o erro dele segue, com o status, para a tela saber se ele estava fora.
    raise e.cause, cause: nil if DO_MOTOR.include?(e.message) && e.cause.is_a?(Waha::Client::Error)

    raise NaoRefeita, e.message
  end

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
