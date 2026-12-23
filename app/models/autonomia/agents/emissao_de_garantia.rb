# == Schema Information
#
# Table name: autonomia_emissoes_de_garantia
#
#  id                :bigint           not null, primary key
#  aceite            :jsonb            not null
#  avisada_em        :datetime
#  certificado       :string
#  chave_da_garantia :string           not null
#  concluida_em      :datetime
#  conferida_em      :datetime
#  entregas          :jsonb            not null
#  erro              :string
#  estado            :string           not null
#  lembrete          :jsonb            not null
#  parcelas          :integer          not null
#  proposta          :jsonb            not null
#  tentada_em        :datetime         not null
#  tentativa         :string           not null
#  vence_em          :date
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
# o número, o identificador e o código da modalidade na Akad, para a equipe achar a emissão mesmo sem a cotação, e, nas
# fiscais, as `dividas` (CDA e auto de infração, #4061). `aceite`: o "sim" do cliente (a mensagem, quando, o preço e a parcela).
#
# `estado`:
# - `preparando`: a proposta está indo; ainda não emitiu nada;
# - `emitindo`: o pedido de emissão saiu ou vai sair;
# - `incerta`: a Akad não confirmou; pode existir apólice e dívida, e a equipe confere (`erro` diz o código da Akad);
# - `emitida`: tem o `certificado`.
#
# `entregas`: a mensagem de cada PDF que já foi para a conversa, por documento (`apolice` ou o número da parcela do boleto). Estar
# aqui não prova que o cliente recebeu: isso é `saidas`.
#
# `vence_em`: o último dia da garantia, da cotação (#3991). `lembrete`: o aviso de vencimento daquela data
# (`SeguroGarantia::LembreteDeVencimento`): `para` (a data a que ele se refere), `estado`, `em`, e conforme o estado a `mensagem`, o
# `motivo` e as `tentativas`. Um por data: a garantia que ganha outra data ganha outro aviso.
class Autonomia::Agents::EmissaoDeGarantia < ApplicationRecord
  self.table_name = 'autonomia_emissoes_de_garantia'

  PREPARANDO = 'preparando'.freeze
  EMITINDO = 'emitindo'.freeze
  INCERTA = 'incerta'.freeze
  EMITIDA = 'emitida'.freeze
  APOLICE = 'apolice'.freeze
  ESTADOS = [PREPARANDO, EMITINDO, INCERTA, EMITIDA].freeze
  # O lembrete de vencimento: uma passada está mandando; a mensagem foi para a conversa e o canal ainda não confirmou; o canal
  # confirmou; foi para a equipe; não cabia avisar (garantia cancelada, já cotada de novo, cliente que recusou mensagens, conversa
  # apagada).
  LEMBRETE_MANDANDO = 'mandando'.freeze
  LEMBRETE_ENVIADO = 'enviado'.freeze
  LEMBRETE_ENTREGUE = 'entregue'.freeze
  LEMBRETE_COM_A_EQUIPE = 'equipe'.freeze
  LEMBRETE_DISPENSADO = 'dispensado'.freeze

  belongs_to :account
  belongs_to :conversation, optional: true
  belongs_to :cotacao, class_name: 'Autonomia::Agents::CotacaoDeGarantia', optional: true, inverse_of: false

  validates :estado, inclusion: { in: ESTADOS }

  # Uma chamada está emitindo agora? Passado o `prazo`, o processo morreu no meio.
  def em_curso?(prazo)
    [PREPARANDO, EMITINDO].include?(estado) && tentada_em > prazo.ago
  end

  # Pode existir apólice e o certificado não veio: a incerta, e a que parou no meio da emissão.
  def sem_confirmacao?(prazo)
    estado == INCERTA || (estado == EMITINDO && !em_curso?(prazo))
  end

  # O que aconteceu com cada PDF que foi para a conversa: `:saiu`, `:pendente` ou `:falhou`, pelo canal
  # (`Operate::SaidaDaMensagem`), ou `:com_a_equipe`, quando virou nota privada ou foi apagado.
  def saidas
    mensagens = Message.where(id: entregas.values).index_by(&:id)
    entregas.transform_values do |id|
      mensagem = mensagens[id]
      mensagem.nil? || mensagem.private? ? :com_a_equipe : ::Autonomia::Agents::Operate::SaidaDaMensagem.estado(mensagem)
    end
  end

  # O lembrete desta data, ou {} quando ainda não houve nenhum para ela.
  def lembrete_da_data
    lembrete.to_h['para'] == vence_em&.iso8601 ? lembrete.to_h : {}
  end

  # Os documentos que ainda não foram para a conversa, a apólice primeiro.
  def faltam
    [APOLICE, *(1..parcelas).map(&:to_s)] - entregas.keys
  end
end
