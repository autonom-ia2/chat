# Cuidar dos comentários (#3306), só para quem segue: em que ponto do caminho está cada pessoa que comentou. O botão do
# privado leva o id desta linha, assinado (`payload`): só ele diz de quem é o toque, nunca o texto.
#
# - `asked_at`: a Meta aceitou o privado com o botão. `person_id`: quem recebeu, no id do Direct; o toque tem de vir dela.
# - `without_button`: a Meta não aceitou o botão, e a pessoa foi convidada a responder. Qualquer resposta vale como toque.
# - `tapped_at`: tocou a primeira vez. `not_following_at`: tocou e não seguia. `reminded_at`: já soube que não apareceu
#   entre os seguidores. `followed_at`: passou a seguir depois disso (o "novo seguidor" que a tela conta).
# - `file_sent_at` e `received_at`: o que já foi entregue. O que saiu não sai de novo, com quantos toques forem.
# - `working_at` e `working_by`: um toque por vez, desde quando e por qual job. Vence em WORKING_TTL, se o processo morrer no
#   meio; o mesmo job, quando volta, continua de onde parou. Sem `working_at`, o job de `working_by` já terminou.
# - `sending_at`: a Meta está sendo chamada. Se ele ficou, o processo morreu ali e a mensagem pode ter saído.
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

  # Um toque por vez, dentro do lock: false quando outro está sendo atendido ou a pessoa já recebeu.
  def pegar!(job_id)
    return false if trabalhando? || received_at

    agora = Time.current
    update!(working_at: agora, working_by: job_id, sending_at: nil, tapped_at: tapped_at || agora, asked_at: asked_at || agora)
  end

  # Só o que ainda é deste job: se ele demorou além de WORKING_TTL, outro toque pode estar sendo atendido.
  def soltar!(job_id)
    self.class.where(id: id, working_by: job_id).update_all(working_at: nil, sending_at: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  # Quem já soube que não apareceu entre os seguidores não ouve de novo a cada mensagem que escrever.
  def calado?
    care.so_seguidor? && reminded_at.present?
  end

  # Os números do caminho de um cuidado, para a tela.
  def self.numeros(care_id)
    asked, tapped, received, novos = where(care_id: care_id).pick(
      Arel.sql('COUNT(asked_at)'), Arel.sql('COUNT(tapped_at)'), Arel.sql('COUNT(received_at)'), Arel.sql('COUNT(followed_at)')
    )
    { asked: asked, tapped: tapped, received: received, new_followers: novos }
  end
end
