# == Schema Information
#
# Table name: autonomia_acessos_da_seguradora
#
#  id                  :bigint           not null, primary key
#  capacidades         :jsonb            not null
#  comissao_percentual :integer
#  conferido_em        :datetime
#  estado              :string           default("nao_conferido"), not null
#  login               :text
#  login_dica          :string
#  motivo              :string
#  seguradora          :string           default("universal"), not null
#  senha               :text
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  autonomia_agent_id  :bigint           not null
#
# Indexes
#
#  index_autonomia_acessos_da_seguradora_on_account_id          (account_id)
#  index_autonomia_acessos_da_seguradora_on_autonomia_agent_id  (autonomia_agent_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (autonomia_agent_id => autonomia_agents.id) ON DELETE => cascade
#
# O acesso do corretor à seguradora (#3211), um por agente. Login e senha ficam cifrados; a tela e o modelo só
# veem o `payload_publico`, que traz a dica do login e nunca o login nem a senha.
class Autonomia::Agents::AcessoDaSeguradora < ApplicationRecord
  self.table_name = 'autonomia_acessos_da_seguradora'

  ESTADOS = %w[nao_conferido ok recusado].freeze
  PONTOS_DA_DICA = '•••'.freeze
  LOGIN_CURTO = 4
  # O Guia nunca grava o login: a senha digitada na conversa ficaria no histórico e nos registros dela. Só na tela
  # (`Guide::Acoes::SO_NA_TELA`); ler o estado (`payload_publico`) segue aberto. A comissão (#3273, PATCH) também só na
  # tela: é financeiro, e o administrador a troca na página do agente. A rota é só PATCH (sem PUT), então uma linha basta.
  SO_NA_TELA_DO_GUIA = {
    'POST autonomia/agents/:agent_id/acesso_da_seguradora' => 'acesso_da_seguradora',
    'PATCH autonomia/agents/:agent_id/acesso_da_seguradora' => 'comissao_do_contratado'
  }.freeze

  belongs_to :account
  belongs_to :agent, class_name: 'Autonomia::Agents::Agent', foreign_key: :autonomia_agent_id,
                     inverse_of: false

  # Incondicional, como Autonomia::Insurance::Connection: sem as chaves do cofre a validação abaixo impede a
  # escrita, então nunca existe linha em texto puro para o `encrypts` tropeçar.
  encrypts :login
  encrypts :senha

  validates :estado, inclusion: { in: ESTADOS }
  # Os fornecedores e os códigos de `motivo` de cada um vêm de `Seguradoras::Fornecedores` (#3273), lidos na validação.
  validates :seguradora, inclusion: { in: ->(_acesso) { Autonomia::Seguradoras::Fornecedores.chaves } }
  validates :autonomia_agent_id, uniqueness: true
  # A comissão (#3273): pontos percentuais inteiros, na faixa do fornecedor; nula = o padrão dele (`comissao_efetiva`).
  validates :comissao_percentual, numericality: { only_integer: true }, allow_nil: true
  validate :motivo_do_fornecedor
  validate :comissao_do_fornecedor
  validate :credenciais_exigem_cofre

  before_validation :derivar_login_dica, if: :login_changed?

  def ok?
    estado == 'ok'
  end

  def tarifa_acordo?
    capacidades.to_h['tarifa_acordo'] == true
  end

  # A comissão que vai na cotação: a escolhida pela corretora ou o padrão do fornecedor; nil no fornecedor sem comissão
  # (a Universal).
  def comissao_efetiva
    regra = regra_da_comissao
    return if regra.nil?

    comissao_percentual || regra[:padrao]
  end

  # `administrador: true` (#3273): mais a comissão efetiva, só no fornecedor que tem comissão e só na linha gravada (a
  # tentativa recusada não é gravada e não tem comissão sua). Comissão é financeiro: quem não administra a conta não a vê.
  def payload_publico(administrador: false)
    publico = { seguradora: seguradora, login_dica: login_dica, estado: estado, motivo: motivo,
                conferido_em: conferido_em }
    return publico unless administrador && persisted? && regra_da_comissao

    publico.merge(comissao_percentual: comissao_efetiva)
  end

  private

  def credenciais_exigem_cofre
    return if login.blank? && senha.blank?
    return if Chatwoot.encryption_configured?

    errors.add(:base, I18n.t('autonomia.insurance.errors.encryption_unavailable'))
  end

  # O `motivo` é um dos códigos do fornecedor deste acesso. Fornecedor fora da lista já é recusado acima.
  def motivo_do_fornecedor
    return if motivo.nil? || Autonomia::Seguradoras::Fornecedores.chaves.exclude?(seguradora)
    return if Autonomia::Seguradoras::Fornecedores.codigos(seguradora).include?(motivo)

    errors.add(:motivo, :inclusion, value: motivo)
  end

  # A comissão só existe no fornecedor que tem `comissao` em `Seguradoras::Fornecedores` e fica dentro da faixa dele. No
  # fornecedor sem comissão (a Universal) ela fica nula.
  def comissao_do_fornecedor
    return if comissao_percentual.nil? || errors.include?(:comissao_percentual)
    return if Autonomia::Seguradoras::Fornecedores.chaves.exclude?(seguradora)

    regra = regra_da_comissao
    return errors.add(:comissao_percentual, :present) if regra.nil?
    return if regra[:faixa].cover?(comissao_percentual)

    errors.add(:comissao_percentual, :inclusion, value: comissao_percentual)
  end

  def regra_da_comissao
    return if Autonomia::Seguradoras::Fornecedores.chaves.exclude?(seguradora)

    Autonomia::Seguradoras::Fornecedores.comissao(seguradora)
  end

  def derivar_login_dica
    self.login_dica = if login.blank?
                        nil
                      elsif login.length > LOGIN_CURTO
                        "#{login.first(2)}•••#{login.last(2)}"
                      else
                        PONTOS_DA_DICA
                      end
  end
end
