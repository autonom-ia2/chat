# Cuidar dos comentários (#3306), só para quem segue: em que ponto do caminho está cada pessoa que comentou. O botão do
# privado leva o id desta linha, assinado (`payload`): só ele diz de quem é o toque, nunca o texto.
#
# - `asked_at`: a Meta aceitou o privado com o botão. `person_id`: quem recebeu, no id do Direct; o toque tem de vir dela.
# - `without_button`: a Meta não aceitou o botão, e a pessoa foi convidada a responder. Qualquer resposta vale como toque.
# - `tapped_at`: tocou a primeira vez. `not_following_at`: tocou e não seguia. `reminded_at`: já soube que não apareceu
#   entre os seguidores. `followed_at`: passou a seguir depois disso (o "novo seguidor" que a tela conta).
# - `file_sent_at` e `received_at`: o que já foi entregue. O que saiu não sai de novo, com quantos toques forem.
# - `working_at`: um toque por vez. Vence em WORKING_TTL, se o processo morrer no meio.
# - `failed_at`: a entrega não saiu, e a conversa já foi passada à equipe uma vez.
class Crm::MetaAdsCommentPath < ApplicationRecord
  self.table_name = 'crm_meta_ads_comment_paths'

  BOTOES = Crm::EntregaDoPrivado::BOTOES_DO_CAMINHO
  # Bem acima da soma dos tempos máximos das chamadas à Meta num toque.
  WORKING_TTL = 2.minutes
  # Até quando a resposta de quem não recebeu o botão vale como toque: o mesmo prazo do privado.
  RESPOSTA_TTL = 7.days

  belongs_to :account
  belongs_to :care, class_name: 'Crm::MetaAdsCommentCare', inverse_of: :paths
  belongs_to :inbox
  belongs_to :conversation, optional: true

  validates :comment_id, presence: true

  scope :esperando_resposta, -> { where(without_button: true, received_at: nil, asked_at: RESPOSTA_TTL.ago..) }

  # [caminho, botão] do payload que a Meta devolve no toque; nil quando ele não é nosso.
  def self.do_payload(payload)
    id, botao = assinador.verified(payload.to_s)
    caminho = BOTOES.include?(botao) ? find_by(id: id) : nil
    caminho && [caminho, botao]
  end

  def self.assinador
    Rails.application.message_verifier('crm_meta_ads_comment_path')
  end

  def payload(botao)
    self.class.assinador.generate([id, botao])
  end

  def trabalhando?
    working_at.present? && working_at.after?(WORKING_TTL.ago)
  end

  # Os números do caminho de um cuidado, para a tela.
  def self.numeros(care_id)
    asked, tapped, received, novos = where(care_id: care_id).pick(
      Arel.sql('COUNT(asked_at)'), Arel.sql('COUNT(tapped_at)'), Arel.sql('COUNT(received_at)'), Arel.sql('COUNT(followed_at)')
    )
    { asked: asked, tapped: tapped, received: received, new_followers: novos }
  end
end
