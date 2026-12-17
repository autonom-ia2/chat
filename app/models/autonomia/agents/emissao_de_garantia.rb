# == Schema Information
#
# Table name: autonomia_emissoes_de_garantia
#
#  id                :bigint           not null, primary key
#  aceite            :jsonb            not null
#  certificado       :string
#  chave_da_garantia :string           not null
#  erro              :string
#  estado            :string           not null
#  parcelas          :integer          not null
#  proposta          :jsonb            not null
#  tentada_em        :datetime         not null
#  tentativa         :string           not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  conversation_id   :bigint
#  cotacao_id        :bigint
#
# Indexes
#
#  idx_autonomia_emissoes_de_garantia_unica                 (account_id,chave_da_garantia) UNIQUE
#  index_autonomia_emissoes_de_garantia_on_conversation_id  (conversation_id)
#  index_autonomia_emissoes_de_garantia_on_cotacao_id       (cotacao_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (cotacao_id => autonomia_cotacoes_de_garantia.id) ON DELETE => nullify
#
# A emissão de um seguro garantia na Akad (#3967), no máximo uma por garantia na conta. Existir a linha é o que impede a
# segunda emissão; por isso ela fica quando a conversa, a cotação ou o agente são apagados. Não guarda dado pessoal. `proposta`:
# o número, o identificador e o código da modalidade na Akad, para a equipe achar a emissão mesmo sem a cotação. `aceite`: o
# "sim" do cliente (a mensagem, quando, o preço e a parcela).
#
# `estado`:
# - `preparando`: a proposta está indo; ainda não emitiu nada;
# - `emitindo`: o pedido de emissão saiu ou vai sair;
# - `incerta`: a Akad não confirmou; pode existir apólice e dívida, e a equipe confere (`erro` diz o código da Akad);
# - `emitida`: tem o `certificado`.
class Autonomia::Agents::EmissaoDeGarantia < ApplicationRecord
  self.table_name = 'autonomia_emissoes_de_garantia'

  PREPARANDO = 'preparando'.freeze
  EMITINDO = 'emitindo'.freeze
  INCERTA = 'incerta'.freeze
  EMITIDA = 'emitida'.freeze
  ESTADOS = [PREPARANDO, EMITINDO, INCERTA, EMITIDA].freeze

  belongs_to :account
  belongs_to :conversation, optional: true
  belongs_to :cotacao, class_name: 'Autonomia::Agents::CotacaoDeGarantia', optional: true, inverse_of: false

  validates :estado, inclusion: { in: ESTADOS }

  # Uma chamada está emitindo agora? Passado o `prazo`, o processo morreu no meio.
  def em_curso?(prazo)
    [PREPARANDO, EMITINDO].include?(estado) && tentada_em > prazo.ago
  end
end
