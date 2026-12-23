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

  # De quem é a chave que pagou o uso (#4085). Vazia: não se sabe (gravado antes da coluna, ou a ida que não voltou), e
  # conta como da conta.
  CHAVE_DA_CONTA = 'conta'.freeze
  CHAVE_DA_PLATAFORMA = 'plataforma'.freeze
  # O Jev só tem a nossa chave (`TypesafeAi::Config`): o uso dele é sempre por nossa conta, inclusive o de antes da coluna.
  JEV = 'jev-'.freeze

  validates :feature, presence: true
  validates :model, presence: true

  scope :since, ->(time) { where('created_at >= ?', time) }
  scope :for_account, ->(account_id) { where(account_id: account_id) }
  scope :por_nossa_conta, -> { where(chave: CHAVE_DA_PLATAFORMA).or(where(chave: nil).where('crm_ai_usage_events.model LIKE ?', "#{JEV}%")) }
  scope :pagos_pela_conta, -> { where(chave: CHAVE_DA_CONTA).or(where(chave: nil).where.not('crm_ai_usage_events.model LIKE ?', "#{JEV}%")) }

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

  private

  def broadcast_usage_created
    Crm::Ai::UsageBroadcastJob.perform_later(id)
  end
end
