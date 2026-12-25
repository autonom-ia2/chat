# == Schema Information
#
# Table name: crm_ai_usage_events
#
#  id                 :bigint           not null, primary key
#  cache_write_tokens :integer          default(0), not null
#  cached_tokens      :integer          default(0), not null
#  chave              :string
#  cost_estimate      :decimal(12, 6)   default(0.0), not null
#  feature            :string           not null
#  input_tokens       :integer          default(0), not null
#  latency_ms         :integer
#  model              :string           not null
#  output_tokens      :integer          default(0), not null
#  reasoning_effort   :string
#  created_at         :datetime         not null
#  account_id         :bigint           not null
#  pipeline_id        :bigint
#
# Indexes
#
#  idx_crm_ai_usage_account_created          (account_id,created_at)
#  idx_crm_ai_usage_account_feature_created  (account_id,feature,created_at)
#
class Crm::AiUsageEvent < ApplicationRecord
  self.table_name = 'crm_ai_usage_events'

  # Append-only telemetria de consumo de IA. NUNCA guarda prompt/instrução/resposta —
  # só metadados de uso (feature, modelo, tokens, custo, latência) p/ o dashboard Gestão IA.
  belongs_to :account

  after_create_commit :broadcast_usage_created

  # De quem é a chave que pagou o uso (#4085), nunca a chave em si. Vazia: gravado antes da coluna, ou a ida que não voltou.
  # Nesse caso, o que veio depois da chave que a conta tem hoje foi pago por ela. O resto não dá para saber: pode ter sido a
  # nossa, ou uma chave da conta que já saiu, e a saída não deixa registro. Conta como uso, sem valor.
  CHAVE_DA_CONTA = 'conta'.freeze
  CHAVE_DA_PLATAFORMA = 'plataforma'.freeze
  # O Jev só tem a nossa chave (`TypesafeAi::Config`): o uso dele é sempre por nossa conta, inclusive o de antes da coluna.
  JEV = 'jev-'.freeze

  validates :feature, presence: true
  validates :model, presence: true
  validates :chave, inclusion: { in: [CHAVE_DA_CONTA, CHAVE_DA_PLATAFORMA] }, allow_nil: true

  scope :since, ->(time) { where('created_at >= ?', time) }
  scope :for_account, ->(account_id) { where(account_id: account_id) }
  scope :por_nossa_conta, -> { where(chave: CHAVE_DA_PLATAFORMA).or(where(chave: nil).where('crm_ai_usage_events.model LIKE ?', "#{JEV}%")) }
  # `desde`: `chave_da_conta_desde` da conta; nil sem chave.
  scope :pagos_pela_conta, lambda { |desde|
    marcados = where(chave: CHAVE_DA_CONTA)
    desde ? marcados.or(sem_marca.where(created_at: desde..)) : marcados
  }
  # Só o que custou: a ida que não voltou não tem valor a dizer.
  scope :sem_saber_quem_pagou, lambda { |desde|
    custou = sem_marca.where('crm_ai_usage_events.cost_estimate > 0')
    desde ? custou.where(created_at: ...desde) : custou
  }
  scope :fora_da_nossa_conta, -> { where(chave: CHAVE_DA_CONTA).or(sem_marca) }
  scope :sem_marca, -> { where(chave: nil).where.not('crm_ai_usage_events.model LIKE ?', "#{JEV}%") }

  # Quando a chave de IA que a conta tem hoje entrou (`Crm::Ai::CredentialResolver`); nil sem chave.
  def self.chave_da_conta_desde(account_id)
    Integrations::Hook.account_hooks.where(account_id: account_id, app_id: 'crm_kanban_ai').pick(:created_at)
  end

  # Agrega gasto por feature numa janela: { feature => { calls:, cost:, ...tokens } }.
  # Modelo é usado internamente para preço/economia, mas nunca é serializado no dashboard/export.
  def self.spend_by_feature(scope = all)
    grouped = scope.group(:feature)
    calls = grouped.count
    cost = grouped.sum(:cost_estimate)
    input = grouped.sum(:input_tokens)
    cached = grouped.sum(:cached_tokens)
    output = grouped.sum(:output_tokens)
    calls.keys.index_with do |feature|
      {
        calls: calls[feature],
        cost: cost[feature] || 0,
        input_tokens: input[feature] || 0,
        cached_tokens: cached[feature] || 0,
        output_tokens: output[feature] || 0
      }
    end
  end

  def por_nossa_conta?
    chave == CHAVE_DA_PLATAFORMA || (chave.nil? && model.to_s.start_with?(JEV))
  end

  def pago_pela_conta?(desde)
    return chave == CHAVE_DA_CONTA if chave

    !por_nossa_conta? && desde.present? && created_at >= desde
  end

  private

  def broadcast_usage_created
    Crm::Ai::UsageBroadcastJob.perform_later(id)
  end
end
