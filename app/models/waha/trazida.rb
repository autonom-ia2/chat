# == Schema Information
#
# Table name: waha_trazidas
#
#  id              :bigint           not null, primary key
#  chegou_em       :datetime
#  com_grupos      :boolean          default(FALSE), not null
#  comecar_em      :datetime         not null
#  comecou_em      :datetime
#  conversas       :jsonb            not null
#  desfecho        :string
#  erro            :string
#  falharam        :integer          default(0), not null
#  ja_existiam     :integer          default(0), not null
#  periodo_fim     :datetime         not null
#  periodo_inicio  :datetime         not null
#  sem_arquivo     :integer          default(0), not null
#  sem_resposta    :integer          default(0), not null
#  situacao        :integer          default("fila"), not null
#  terminou_em     :datetime
#  trazidas        :integer          default(0), not null
#  ultimo_sinal_em :datetime
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  chegou_id       :text
#  inbox_id        :bigint           not null
#  user_id         :bigint
#
# Indexes
#
#  index_waha_trazidas_on_account_id      (account_id)
#  index_waha_trazidas_on_inbox_id        (inbox_id)
#  index_waha_trazidas_on_inbox_id_ativa  (inbox_id) UNIQUE WHERE (situacao = ANY (ARRAY[0, 1]))
#  index_waha_trazidas_on_user_id         (user_id) WHERE (user_id IS NOT NULL)
#  index_waha_trazidas_uma_por_vez        (situacao) UNIQUE WHERE (situacao = 1)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# Um pedido de trazer para o painel as conversas do período em que o WhatsApp da caixa ficou desconectado (#3326).
#
# O caminho: `fila` → `trazendo` → `pronta`, `parou` ou `falhou`. Enquanto o conector entrega, `desfecho` está vazio. Quando ele
# termina (ou some), `desfecho` diz como, nenhuma mensagem entra mais, e a situação só muda depois de Waha::Trazidas::Arrumar.
# `desfeita` é uso interno (Waha::Trazidas::Desfazer), e a tela a ignora.
#
# O banco garante uma `trazendo` na instalação inteira e uma ativa por caixa.
class Waha::Trazida < ApplicationRecord
  self.table_name = 'waha_trazidas'

  # A marca na mensagem, na conversa e no contato que nasceram de uma importação (`additional_attributes`).
  CHAVE = 'trazida_id'.freeze
  # Na conversa que a importação deixou sem resposta, ou de que tirou a espera: a última atividade daquele momento, em segundos.
  # Enquanto for a mesma, ninguém falou depois, e as rotinas que fecham ou distribuem conversa a deixam quieta.
  QUIETA = 'trazida_quieta_ate'.freeze
  DESFECHOS = %w[pronta parou falhou].freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :user, optional: true

  enum :situacao, { fila: 0, trazendo: 1, pronta: 2, parou: 3, falhou: 4, desfeita: 5 }

  validates :desfecho, inclusion: { in: DESFECHOS }, allow_nil: true

  scope :ativas, -> { where(situacao: %i[fila trazendo]) }

  def self.ultima_da(inbox)
    where(inbox_id: inbox.id).where.not(situacao: :desfeita).order(:id).last
  end

  def ativa?
    fila? || trazendo?
  end

  # O conector ainda pode entregar mensagens.
  def recebendo?
    trazendo? && desfecho.nil?
  end

  # Parou de receber, e as conversas ainda não foram arrumadas.
  def arrumando?
    trazendo? && desfecho.present?
  end

  # Cada começo é uma rodada. O conector devolve o número que recebeu: uma leitura antiga não entrega nem encerra a nova.
  def rodada
    comecou_em.to_i
  end

  # Os ids das conversas que têm mensagem desta importação. Um dia por vez, pela conta e pela data, que têm índice: a marca da
  # importação não tem, e 90 dias de uma vez passariam do tempo do banco numa conta grande.
  def conversas_com_mensagens
    ids = Set.new
    dia = periodo_inicio
    while dia <= periodo_fim
      ids.merge(Message.unscoped.where(account_id: account_id, inbox_id: inbox_id, created_at: dia...(dia + 1.day))
                       .importadas(id).distinct.pluck(:conversation_id))
      dia += 1.day
    end
    ids.sort
  end

  def no_periodo?(data)
    data.between?(periodo_inicio, periodo_fim)
  end

  # Parou de receber. Arrumar as conversas e mudar a situação é do job. Repetido, não faz nada.
  def encerrar!(desfecho, erro: nil, falharam: 0, ja_existiam: 0)
    encerrou = with_lock do
      next false unless recebendo?

      agora = Time.current
      update!(desfecho: desfecho, erro: erro, terminou_em: agora, ultimo_sinal_em: agora, falharam: self.falharam + falharam,
              ja_existiam: self.ja_existiam + ja_existiam)
    end
    Waha::Trazidas::ArrumarJob.perform_later(id) if encerrou
    encerrou
  end

  def push_event_data
    { id: id, inbox_id: inbox_id, situacao: situacao }
  end
end
