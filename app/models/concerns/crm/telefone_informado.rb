# O telefone que uma pessoa deixou (#4010), guardado em E.164. Vazio vira nulo. Quem formata é o CampoDeTelefone, na tela.
module Crm::TelefoneInformado
  extend ActiveSupport::Concern

  included do
    before_validation { self.phone = phone.to_s.strip.presence }
    validate :telefone_em_e164
  end

  private

  def telefone_em_e164
    return if phone.nil? || (phone.start_with?('+') && TelephoneNumber.valid?(phone))

    errors.add(:phone, :invalid)
  end
end
