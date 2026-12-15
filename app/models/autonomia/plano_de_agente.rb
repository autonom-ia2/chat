# O PLANO DE UM AGENTE COBRADO NA CONTA (#3719, decisão 1): o Agente de Cotação, cada contratado do catálogo e a
# Prospecção (#3912) têm no máximo uma linha por conta. Ela guarda:
# - o preço por mês, a moeda e os dias grátis GRAVADOS quando a conta começa (oferta, contratação, contas atuais ou
#   super admin), lidos de `PrecosDosAgentes` naquele momento. Depois de gravados não mudam: o preço novo da instalação
#   só vale para quem ainda não começou (decisão 2);
# - `gratis_desde`: quando os dias grátis começaram (a criação do primeiro agente daquele tipo na conta). Nulo enquanto
#   o agente não existe; gravado uma vez, não muda (recontratar não reinicia a contagem);
# - a liberação sem cobrança (`liberado` e `liberado_em`): conta liberada nunca pausa;
#
# A ÚNICA EXCEÇÃO à regra de que o gravado não muda (decisão do Rodrigo de 12/12, "Só enquanto zerado"): o plano com
# preço 0 segue a instalação. Quando a instalação sai do 0, `PlanosDeAgente::SaidaDoZero` grava nele, com `update_all`
# (sem passar por `gravados_nao_mudam`), o preço e os dias da instalação daquele momento e `gratis_desde` = agora.
# Só esse serviço pode, e só em plano com preço 0. Depois disso o plano volta a ser imutável.
# - `origem`: de onde a linha veio.
#
# O aceite da cobrança e a parada (PR 2) ficam num registro à parte, só de inserção, que aponta para esta linha: aqui
# nunca se grava um aceite. `Contratados::Gratis` lê o plano quando ele existe.
class Autonomia::PlanoDeAgente < ApplicationRecord
  self.table_name = 'autonomia_planos_de_agente'

  AGENTE_DE_COTACAO = 'agente_de_cotacao'.freeze
  # #3912: a página de Prospecção, cobrada como a Cotação. Não tem agente: os dias grátis contam do "Quero testar
  # grátis" (o plano grava o começo), e a pausa para só as buscas novas (`Prospecting::Config`).
  PROSPECCAO = 'prospeccao'.freeze
  # A oferta do Agente de Cotação (PR 3), a contratação de um modelo do catálogo, a tarefa das contas atuais
  # (decisão 4) e a liberação marcada pelo super admin.
  ORIGENS = %w[oferta contratacao legado super_admin].freeze
  # O que foi gravado no começo e não muda mais.
  GRAVADOS = %w[account_id agente preco_mensal_centavos moeda dias_gratis].freeze

  belongs_to :account

  validates :agente, inclusion: { in: ->(_) { agentes } }
  validates :origem, inclusion: { in: ORIGENS }
  validates :moeda, presence: true
  validates :preco_mensal_centavos, :dias_gratis, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :gravados_nao_mudam, on: :update

  before_validation :carimbar_liberacao

  scope :da_conta, ->(account) { where(account_id: account.id) }

  # -> os agentes que têm plano: o Agente de Cotação, os modelos do catálogo dos contratados e a Prospecção (#3912).
  def self.agentes
    [AGENTE_DE_COTACAO, *Autonomia::Agents::Contratados::MODELOS.keys, PROSPECCAO]
  end

  # O aviso do sino da Cotação (Notification `cotacao_plano`, #3719 PR 4) tem esta linha como ator: só o id.
  def push_event_data
    { id: id }
  end

  def self.de(account, agente)
    find_by(account_id: account.id, agente: agente.to_s)
  end

  # O plano saiu do preço 0 (#3719, "Só enquanto zerado")? INVARIANTE: `gratis_desde` só passa do dia do início
  # (`Contratados::Gratis.inicio_do_zero`) pela `PlanosDeAgente::SaidaDoZero`. Nos contratados, o início é o primeiro
  # contratado do modelo na conta; na Cotação, que pode começar com um agente antigo, é o próprio plano (o primeiro
  # agente criado depois dele, ou a criação do plano). Todo outro caminho (legado, contratação, liberação do super
  # admin, o SQL das contas atuais, a oferta e o "Começar" da Cotação, que gravam agora) grava o próprio início. O
  # spec de guarda (`plano_de_agente_spec.rb`) quebra se um caminho novo gravar `gratis_desde`; se ele precisar de outra
  # data, troque esta conta por um campo explícito (`saiu_do_zero_em`). A comparação é pelo dia no fuso da conta, como
  # a contagem, nunca pelo horário. Nenhum outro lugar refaz esta conta.
  def saiu_do_zero?(inicio, fuso)
    return false if gratis_desde.nil? || inicio.nil?

    gratis_desde.in_time_zone(fuso).to_date > inicio.in_time_zone(fuso).to_date
  end

  private

  # Quando a liberação foi ligada: o banco exige `liberado_em` com ela ligada e nulo com ela desligada.
  def carimbar_liberacao
    return unless will_save_change_to_liberado? || new_record?

    self.liberado_em = liberado? ? (liberado_em || Time.current) : nil
  end

  # Preço, moeda, dias, conta e agente gravados no começo não mudam; `gratis_desde` só vai de nulo para uma data.
  def gravados_nao_mudam
    GRAVADOS.each { |campo| errors.add(campo, :invalid) if will_save_change_to_attribute?(campo) }
    errors.add(:gratis_desde, :invalid) if gratis_desde_in_database.present? && will_save_change_to_gratis_desde?
  end
end
