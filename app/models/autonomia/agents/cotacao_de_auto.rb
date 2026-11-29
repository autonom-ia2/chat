# == Schema Information
#
# Table name: autonomia_cotacoes_de_auto
#
#  id                 :bigint           not null, primary key
#  chave_do_pedido    :string           not null
#  condicoes          :jsonb            not null
#  dados_pessoais     :text
#  expira_em          :datetime
#  gravado            :jsonb            not null
#  opcoes             :jsonb            not null
#  pdf                :jsonb            not null
#  planos             :jsonb            not null
#  proposta           :jsonb
#  veiculo            :jsonb            not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  autonomia_agent_id :bigint           not null
#  conversation_id    :bigint           not null
#  quote_id           :string           not null
#
# Indexes
#
#  idx_autonomia_cotacoes_de_auto_pedido                      (conversation_id,chave_do_pedido)
#  index_autonomia_cotacoes_de_auto_on_account_id             (account_id)
#  index_autonomia_cotacoes_de_auto_on_autonomia_agent_id     (autonomia_agent_id)
#  index_autonomia_cotacoes_de_auto_on_conversation_id_and_id (conversation_id,id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (autonomia_agent_id => autonomia_agents.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
# A cotação de auto da Justos numa conversa (#3273). Dado pessoal (CPF, placa/chassi, CEPs, nome/nascimento/sexo achados
# pelo CPF, condutor principal, e-mail, telefone) só em `dados_pessoais`, um JSON cifrado com chaves string; as colunas
# jsonb (`veiculo`, `condicoes`, `opcoes`, `planos`, `gravado`, `pdf`, `proposta`) nunca levam dado pessoal nem comissão.
# Sem callbacks: quem grava são as ferramentas do Seguro Auto.
class Autonomia::Agents::CotacaoDeAuto < ApplicationRecord
  self.table_name = 'autonomia_cotacoes_de_auto'

  belongs_to :account
  belongs_to :conversation
  belongs_to :agent, class_name: 'Autonomia::Agents::Agent', foreign_key: :autonomia_agent_id, inverse_of: false

  # `serialize` antes de `encrypts`: a cifra recebe o JSON já serializado. `type: Hash` faz a coluna nula ler `{}`.
  # Incondicional, como AcessoDaSeguradora: sem as chaves do cofre a validação abaixo impede a escrita, então nunca
  # existe linha em texto puro para o `encrypts` tropeçar.
  serialize :dados_pessoais, coder: JSON, type: Hash
  encrypts :dados_pessoais

  validate :dados_exigem_cofre
  validate :mesma_conta

  # A última cotação DESTE agente na conversa: a de outro agente (outra corretora, outro acesso) não vira simulação nem
  # proposta com o acesso deste.
  def self.ultima_da_conversa(conversation_id, agent_id)
    where(conversation_id: conversation_id, autonomia_agent_id: agent_id).order(:id).last
  end

  def plano(chave)
    planos.to_a.find { |plano| plano['chave'] == chave }
  end

  # Sem `expira_em` não há como garantir o preço: vale como vencida, como na busca da mesma cotação (`expira_em > agora`).
  def vencida?(agora = Time.current)
    expira_em.nil? || expira_em <= agora
  end

  def renovacao?
    condicoes.to_h['renovacao'] == true
  end

  private

  def dados_exigem_cofre
    return if dados_pessoais.blank?
    return if Chatwoot.encryption_configured?

    errors.add(:base, I18n.t('autonomia.contratados.errors.cofre_dos_dados_pessoais'))
  end

  # A linha guarda CPF e placa: conversa e agente têm de ser da conta da linha, para que um erro de quem grava não
  # ponha o dado pessoal de uma conta sob outra.
  def mesma_conta
    errors.add(:conversation, :invalid) if conversation && conversation.account_id != account_id
    errors.add(:agent, :invalid) if agent && agent.account_id != account_id
  end
end
