# O telefone que uma pessoa deixou (#4010), guardado em E.164: espaço, traço e texto em volta saem. Vazio vira nulo.
module Crm::TelefoneInformado
  extend ActiveSupport::Concern

  included do
    before_validation :arrumar_telefone
    validate :telefone_em_e164
  end

  private

  # Sem o + na frente não se sabe o país: fica como veio, e a validação recusa.
  def arrumar_telefone
    self.phone = phone.to_s.strip.presence
    self.phone = TelephoneNumber.parse(phone).e164_number if telefone_valido?
  end

  def telefone_valido?
    phone.present? && phone.start_with?('+') && TelephoneNumber.valid?(phone)
  end

  def telefone_em_e164
    errors.add(:phone, :invalid) unless phone.nil? || telefone_valido?
  end
end
