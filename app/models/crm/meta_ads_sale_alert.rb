# Vender na conversa (#4010): quais avisos uma pessoa da equipe quer receber nesta conta. Quem nunca mexeu não tem linha e
# recebe os três.
#
# - `wants`: alguém quer comprar. `price`: perguntaram um preço que a atendente não sabe. `direct_stopped`: o Direct ficou
#   sem ninguém respondendo.
# - `phone`: o WhatsApp onde ela quer ser avisada. `no_phone_at`: disse que não tem outro número.
class Crm::MetaAdsSaleAlert < ApplicationRecord
  self.table_name = 'crm_meta_ads_sale_alerts'

  include Crm::TelefoneInformado

  belongs_to :account
  belongs_to :user

  validates :user_id, uniqueness: { scope: :account_id }
  validate :pessoa_da_conta
  validates :wants, :price, :direct_stopped, inclusion: { in: [true, false] }

  # As escolhas da pessoa, ou as de saída (ainda sem gravar).
  def self.da_pessoa(account_id:, user_id:)
    find_or_initialize_by(account_id: account_id, user_id: user_id)
  end

  private

  # Quem saiu da conta com a tela aberta não deixa o número lá de novo. A trava vale até o fim do save: a saída que chega
  # junto espera, e apaga a linha que acabou de ser gravada (AccountUser#apagar_avisos_de_venda).
  def pessoa_da_conta
    errors.add(:user, :invalid) unless AccountUser.lock('FOR KEY SHARE').exists?(account_id: account_id, user_id: user_id)
  end
end
