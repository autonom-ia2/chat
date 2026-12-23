# Uma conversa por voz com o Guia (#4086), do toque em "Conversar" até o fim: quanto durou, quanto custou e por que
# acabou. O que foi dito não fica aqui: vira turno da conversa escrita (`Autonomia::Guide::Turno`).
#
# Uma aberta por pessoa (índice único parcial): abrir em outra aba, aparelho ou conta tira o lugar da
# anterior na hora (`encerrando`), e ela se encerra na OpenAI em seguida (`encerrada`, já com os segundos e o custo).
class Autonomia::Guide::SessaoDeVoz < ApplicationRecord
  self.table_name = 'autonomia_guide_voice_sessions'

  ABERTA = 'aberta'.freeze
  ENCERRANDO = 'encerrando'.freeze
  ENCERRADA = 'encerrada'.freeze
  STATUS = [ABERTA, ENCERRANDO, ENCERRADA].freeze
  # Qual credencial abriu a sessão (a `source` do `Crm::Ai::CredentialResolver`): só ela a encerra.
  ORIGENS_DA_CHAVE = %w[hook system].freeze

  belongs_to :account
  belongs_to :user
  belongs_to :conversa, class_name: 'Autonomia::Guide::Conversa', foreign_key: :conversation_id, optional: true, inverse_of: false

  validates :sessao_id, presence: true, uniqueness: true
  validates :modelo, presence: true
  validates :status, inclusion: { in: STATUS }
  validates :origem_da_chave, inclusion: { in: ORIGENS_DA_CHAVE }

  scope :de, ->(account, user) { where(account: account, user: user) }
  scope :abertas, -> { where(status: ABERTA) }
  scope :encerrando, -> { where(status: ENCERRANDO) }
  scope :por_encerrar, -> { where.not(status: ENCERRADA) }

  # A pessoa deixou esta voz; falta encerrar na OpenAI (`EncerrarVozJob`). Só mexe nas abertas. -> quantas saíram.
  def self.tirar_do_ar(sessoes, motivo:)
    sessoes.abertas.update_all(status: ENCERRANDO, motivo: motivo, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def encerrando? = status == ENCERRANDO
end
