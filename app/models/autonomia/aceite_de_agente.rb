# #3719 PR 2 (decisão 5): o registro de cada aceite da cobrança de um agente ("OK, quero continuar") e de cada parada
# ("Parar a cobrança"). Só de inserção: cada toque grava uma linha nova, com o texto exato da janela, a versão dela, o
# preço e as datas que ela mostrou, e de onde veio o toque.
#
# Guardado para sempre, no desenho do consentimento de cobranças da Meta (`WhatsappTemplateConsent`): o Postgres recusa
# UPDATE, DELETE e TRUNCATE (gatilho da migration 20261211193547), e o app também não muda nem apaga (`readonly?`). Sem
# chave estrangeira: conta, plano ou usuário apagados deixam a linha intacta. `user_name` guarda o nome de quem tocou no
# momento da gravação, para o "quem" sobreviver ao usuário apagado.
#
# O estado atual é a última linha por (conta, agente): `ultima(account, agente)`.
# - ACEITOU: a cobrança vale a partir de `cobra_desde` (mês cheio a partir desse dia, decisão 13);
# - PAROU: o agente atende até `atende_ate` (o último dia grátis, ou o fim do mês já pago) e depois pausa.
class Autonomia::AceiteDeAgente < ApplicationRecord
  self.table_name = 'autonomia_aceites_de_agente'

  ACEITOU = 'aceitou'.freeze
  PAROU = 'parou'.freeze
  # De onde veio o toque, decidido pelo servidor com a situação do momento: nos dias grátis, na pausa, ou voltando
  # atrás de uma parada que ainda não chegou ao fim.
  DE_ONDE = %w[dias_gratis pausa desfazer pagando].freeze

  belongs_to :account, optional: true
  belongs_to :user, optional: true
  belongs_to :plano, class_name: 'Autonomia::PlanoDeAgente', optional: true

  validates :account, :plano, presence: true, on: :create
  validates :agente, inclusion: { in: ->(_) { Autonomia::PlanoDeAgente.agentes } }
  validates :acao, inclusion: { in: [ACEITOU, PAROU] }
  validates :de_onde, inclusion: { in: DE_ONDE }
  validates :preco_mensal_centavos, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :moeda, :versao_aviso, :texto_aviso, presence: true
  validates :cobra_desde, presence: true, if: -> { acao == ACEITOU }
  validates :atende_ate, presence: true, if: -> { acao == PAROU }
  validate :plano_da_conta, on: :create
  validate :usuario_da_conta, on: :create

  scope :ordem_de_gravacao, -> { order(:created_at, :id) }

  # -> o aceite que abriu o ciclo que está valendo, nos registros de uma conta e agente em ordem de gravação: desfazer
  # uma parada grava um aceite novo, mas o ciclo (e o "pagando desde") continua o do aceite de antes (#3719 PR 5b).
  def self.origem_do_ciclo(registros)
    aceites = registros.select(&:aceitou?)
    indice = aceites.size - 1
    indice -= 1 while indice.positive? && aceites[indice].de_onde == 'desfazer'
    aceites[indice] if indice >= 0
  end

  before_create :copiar_nome_de_quem_tocou
  # Com o OK, o aviso do sino do último dia ou da pausa não vale mais para ninguém que administra a conta (#3912 PR 4).
  after_create_commit -> { Autonomia::NotificacaoDoPlano.apagar_do_plano!(plano) }, if: :aceitou?

  def self.ultima(account, agente)
    where(account_id: account.id, agente: agente.to_s).ordem_de_gravacao.last
  end

  def aceitou?
    acao == ACEITOU
  end

  def parou?
    acao == PAROU
  end

  # Quem tocou: o nome copiado na gravação; o usuário só se a cópia faltar.
  def quem
    user_name || user&.name
  end

  def readonly?
    persisted?
  end

  private

  def plano_da_conta
    return if plano.nil? || account.nil?

    errors.add(:plano, :invalid) unless plano.account_id == account_id && plano.agente == agente
  end

  # Sem chave estrangeira, quem confere é o model: quem tocou precisa ser usuário da conta.
  def usuario_da_conta
    return if user.nil? || account.nil?

    errors.add(:user, :invalid) unless AccountUser.exists?(account_id: account_id, user_id: user.id)
  end

  # O nome de quem tocou. O super admin não é usuário da conta (#3719 PR 5b): grava `user: nil` com o nome dele já
  # preenchido ("Super admin: nome · e-mail"), e esse nome fica.
  def copiar_nome_de_quem_tocou
    self.user_name = user.name if user
  end
end
