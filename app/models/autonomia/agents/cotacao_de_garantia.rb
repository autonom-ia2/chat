# == Schema Information
#
# Table name: autonomia_cotacoes_de_garantia
#
#  id                 :bigint           not null, primary key
#  chave_da_garantia  :string           not null
#  chave_do_pedido    :string           not null
#  cotacao            :jsonb            not null
#  dados_pessoais     :text
#  emissao            :jsonb            not null
#  emissao_em         :datetime
#  emissao_estado     :string
#  expira_em          :datetime
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  autonomia_agent_id :bigint           not null
#  conversation_id    :bigint           not null
#
# Indexes
#
#  idx_autonomia_cotacoes_de_garantia_pedido                      (conversation_id,chave_do_pedido)
#  idx_autonomia_cotacoes_de_garantia_uma_emissao                 (account_id,chave_da_garantia) UNIQUE WHERE (emissao_estado IS NOT NULL)
#  index_autonomia_cotacoes_de_garantia_on_account_id             (account_id)
#  index_autonomia_cotacoes_de_garantia_on_autonomia_agent_id     (autonomia_agent_id)
#  index_autonomia_cotacoes_de_garantia_on_conversation_id_and_id (conversation_id,id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (autonomia_agent_id => autonomia_agents.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
# A cotação de seguro garantia da Akad numa conversa (#3967). `cotacao` é o recorte da Akad (`Akad::Recortes.cotacao`) sem o
# nome nem o documento de quem recebe a garantia, que pode ser uma pessoa: esses e o `para_emitir` (o que a emissão devolve à
# Akad) ficam só em `dados_pessoais`, um JSON cifrado. Sem callbacks.
#
# A EMISSÃO (`emissao_estado`), escrita só por `SeguroGarantia::Emissao`:
# - nulo: nada saiu;
# - `preparando`: a proposta está indo; ainda não emitiu nada;
# - `emitindo`: o pedido de emissão saiu ou vai sair;
# - `incerta`: a Akad não confirmou; pode existir apólice e dívida, e a equipe confere;
# - `emitida`: `emissao` tem o certificado.
class Autonomia::Agents::CotacaoDeGarantia < ApplicationRecord
  self.table_name = 'autonomia_cotacoes_de_garantia'

  PREPARANDO = 'preparando'.freeze
  EMITINDO = 'emitindo'.freeze
  INCERTA = 'incerta'.freeze
  EMITIDA = 'emitida'.freeze
  ESTADOS = [PREPARANDO, EMITINDO, INCERTA, EMITIDA].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :agent, class_name: 'Autonomia::Agents::Agent', foreign_key: :autonomia_agent_id, inverse_of: false

  # `serialize` antes de `encrypts`, e cifra incondicional: ver `CotacaoDeAuto`.
  serialize :dados_pessoais, coder: JSON, type: Hash
  encrypts :dados_pessoais

  validates :emissao_estado, inclusion: { in: ESTADOS }, allow_nil: true
  validate :dados_exigem_cofre
  validate :mesma_conta

  # A última cotação DESTE agente na conversa.
  def self.ultima_da_conversa(conversation_id, agent_id)
    where(conversation_id: conversation_id, autonomia_agent_id: agent_id).order(:id).last
  end

  # Sem `expira_em` não há como garantir o preço: vale como vencida.
  def vencida?(agora = Time.current)
    expira_em.nil? || expira_em <= agora
  end

  # As quantidades de parcelas que a Akad ofereceu nesta cotação.
  def parcela?(vezes)
    cotacao['parcelas'].to_a.any? { |parcela| parcela['vezes'] == vezes }
  end

  def para_emitir
    dados_pessoais['para_emitir'].to_h
  end

  private

  def dados_exigem_cofre
    return if dados_pessoais.blank? || Chatwoot.encryption_configured?

    errors.add(:base, I18n.t('autonomia.contratados.errors.cofre_dos_dados_pessoais'))
  end

  # Conversa e agente da conta da linha, para o dado pessoal de uma conta não ficar sob outra.
  def mesma_conta
    errors.add(:conversation, :invalid) if conversation && conversation.account_id != account_id
    errors.add(:agent, :invalid) if agent && agent.account_id != account_id
  end
end
