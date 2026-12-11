# == Schema Information
#
# Table name: autonomia_agent_voice_versions
#
#  id                 :bigint           not null, primary key
#  estagio            :string           not null
#  modelo             :string           not null
#  relatorio          :jsonb            not null
#  source_hash        :string           not null
#  status             :string           not null
#  texto              :text
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  autonomia_agent_id :bigint           not null
#
# Indexes
#
#  idx_autonomia_voice_versions_agent_hash              (autonomia_agent_id,source_hash) UNIQUE
#  index_autonomia_agent_voice_versions_on_account_id  (account_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (autonomia_agent_id => autonomia_agents.id) ON DELETE => cascade
#
# A versão de voz preparada da instrução de um agente (#3729, Voz::Preparo): uma por agente e por hash da instrução.
# Em sombra: guardada e medida, ainda não usada na ligação. O cliente não vê nem escreve nada aqui; a versão inválida
# fica só no registro, com o motivo no relatório.
class Autonomia::Agents::VoiceVersion < ApplicationRecord
  self.table_name = 'autonomia_agent_voice_versions'

  ESTAGIOS = %w[e0 e1].freeze
  STATUS = %w[valida invalida].freeze

  belongs_to :agent, class_name: 'Autonomia::Agents::Agent', foreign_key: :autonomia_agent_id, inverse_of: :voice_versions
  belongs_to :account

  # A unicidade (agente, hash) é do índice: a corrida entre duas preparações vira RecordNotUnique, que o Preparo descarta.
  validates :source_hash, presence: true
  validates :estagio, inclusion: { in: ESTAGIOS }
  validates :status, inclusion: { in: STATUS }
  validates :modelo, presence: true
  validates :texto, presence: true, if: -> { status == 'valida' }
  validates :texto, length: { maximum: Autonomia::Agents::Agent::MAX_INSTRUCTION_LENGTH * 2 }

  def valida?
    status == 'valida'
  end
end
