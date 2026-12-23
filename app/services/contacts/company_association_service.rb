class Contacts::CompanyAssociationService
  def find_or_create_by_name_or_domain(account, name:, domain: nil)
    name = name&.strip.presence
    companies = account.companies

    if domain.present?
      companies.find_or_create_by!(domain: domain.downcase) do |company|
        company.name = name || company_name_from_domain(company.domain)
      end
    elsif name
      companies.where('LOWER(name) = ?', name.downcase).first_or_create!(name: name)
    end
  end

  def associate_company_from_email(contact)
    return nil if skip_association?(contact)

    company = find_or_create_company(contact)
    if company
      # rubocop:disable Rails/SkipsModelValidations
      # Using update_column and increment_counter to avoid triggering callbacks while maintaining counter cache
      contact.transaction do
        contact.update_columns(company_id: company.id, additional_attributes: contact_attributes_with_company_name(contact, company))
      end
      Company.increment_counter(:contacts_count, company.id)
      # rubocop:enable Rails/SkipsModelValidations
      company.record_activity_at!(contact.last_activity_at) if contact.last_activity_at.present?
    end
    company
  end

  private

  def skip_association?(contact)
    return true if contact.company_id.present?
    return true if contact.email.blank?

    detector = Companies::BusinessEmailDetectorService.new(contact.email)
    return true unless detector.perform

    false
  end

  def find_or_create_company(contact)
    domain = extract_domain(contact.email)
    company_name = derive_company_name(contact, domain)

    Company.find_or_create_by!(account: contact.account, domain: domain) do |company|
      company.name = company_name
    end
  rescue ActiveRecord::RecordNotUnique
    # If another process created it first, just find that
    Company.find_by(account: contact.account, domain: domain)
  end

  def extract_domain(email)
    email.split('@').last&.downcase
  end

  def derive_company_name(contact, domain)
    contact.additional_attributes&.dig('company_name') || company_name_from_domain(domain)
  end

  def company_name_from_domain(domain)
    domain.partition('.').first.tr('-_', ' ').titleize
  end

  def contact_attributes_with_company_name(contact, company)
    # Fork (#4066): os atributos do banco, com a linha travada. Os da memória apagariam o que outro gravou na ficha neste meio-tempo.
    Contact.where(id: contact.id).lock.pick(:additional_attributes).to_h.merge('company_name' => company.name)
  end
end
