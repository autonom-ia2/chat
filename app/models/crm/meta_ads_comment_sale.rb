# Vender na conversa (#4010): em que ponto da venda está uma conversa que nasceu de um comentário. Uma linha por conversa em
# cada cuidado.
#
# - `offered_at`: a pessoa ouviu a oferta. `declined_at`: disse não.
# - `wants_at` e `wants_message`: quis comprar, e em qual mensagem. A fala não é copiada: lê-se da mensagem.
# - `price_asked_at` e `price_message`: perguntou um preço que a atendente não sabe.
# - `alerted_at`: quando o aviso saiu para um aparelho da equipe.
# - `phone` e `best_time`: o WhatsApp que a pessoa deixou, e o melhor horário. Ficam aqui, e não no contato, para não juntar
#   duas pessoas pelo número. São dado pessoal: saem com a conversa, o cuidado e a conta, pela chave do banco.
# - `asked_phone_again_at`: o número foi pedido de novo antes de o prazo da conversa acabar, uma vez só.
# - `contacted_at`: alguém da equipe já chamou a pessoa.
class Crm::MetaAdsCommentSale < ApplicationRecord
  self.table_name = 'crm_meta_ads_comment_sales'

  BEST_TIME_LIMIT = 100

  include Crm::TelefoneInformado

  belongs_to :account
  belongs_to :care, class_name: 'Crm::MetaAdsCommentCare', inverse_of: :sales
  belongs_to :conversation
  # Sem chave no banco: a mensagem apagada sozinha deixa só o id.
  belongs_to :wants_message, class_name: 'Message', optional: true
  belongs_to :price_message, class_name: 'Message', optional: true

  validates :conversation_id, uniqueness: { scope: :care_id }
  validates :best_time, length: { maximum: BEST_TIME_LIMIT }
  validate :tudo_da_mesma_conta
  validate :mensagens_desta_conversa

  private

  def tudo_da_mesma_conta
    errors.add(:care, :invalid) if care && care.account_id != account_id
    errors.add(:conversation, :invalid) if conversation && conversation.account_id != account_id
  end

  # A fala é lida da mensagem: a de outra conversa, ou de outra conta, mostraria o que outra pessoa escreveu.
  def mensagens_desta_conversa
    %i[wants_message price_message].each do |qual|
      mensagem = public_send(qual)
      next if mensagem.nil? || (mensagem.conversation_id == conversation_id && mensagem.account_id == account_id)

      errors.add(qual, :invalid)
    end
  end
end
