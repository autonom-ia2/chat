class Contacts::FilterService < FilterService
  ATTRIBUTE_MODEL = 'contact_attribute'.freeze

  def initialize(account, user, params)
    @account = account
    # TODO: Change the order of arguments in FilterService maybe?
    # account, user, params makes more sense
    super(params, user)
  end

  def perform(count: true)
    validate_query_operator
    @contacts = query_builder(@filters['contacts'])

    {
      contacts: @contacts,
      count: count ? @contacts.count : nil
    }
  end

  def filter_values(query_hash)
    current_val = query_hash['values'][0]
    if query_hash['attribute_key'] == 'phone_number'
      "+#{current_val&.delete('+')}"
    elsif query_hash['attribute_key'] == 'country_code'
      current_val.downcase
    elsif query_hash['attribute_key'] == 'relacao'
      relacao_value(query_hash['values'])
    else
      current_val.is_a?(String) ? current_val.downcase : current_val
    end
  end

  def base_relation
    @account.contacts.resolved_contacts(use_crm_v2: @account.feature_enabled?('crm_v2'))
  end

  def filter_config
    {
      entity: 'Contact',
      table_name: 'contacts'
    }
  end

  # #3151: "Criada em" e "Última atividade" contam o dia no fuso da conta.
  def fuso_dos_filtros_de_data
    @fuso_dos_filtros_de_data ||= Filters::DateFilterHelper.fuso_da_conta(@account)
  end

  private

  # Este contato é (#2084/#2085): a tela manda um nome ("parceiro"); a coluna guarda o número do enum. Só com a flag
  # contato_relacao, e um valor só: o resto dá InvalidValue em vez de filtrar pela metade.
  # Com a flag de pessoa próxima desligada, quem foi marcado próxima vale como interessado (Crm::Relacao.que_vale): os dois números.
  def relacao_value(valores)
    nomes = Array.wrap(valores)
    invalido = -> { raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: 'relacao') }
    invalido.call unless nomes.one? && ::Crm::Relacao.ligada?(@account)
    invalido.call unless ::Crm::Relacao.aceita?(@account, nomes.first.to_s.downcase)

    numeros = Contact.defined_enums.fetch('relacao')
    numero = numeros.fetch(nomes.first.to_s.downcase) { invalido.call }
    numero == numeros['interessado'] && !::Crm::Relacao.proxima_ligada?(@account) ? [numero, numeros[::Crm::Relacao::PROXIMA]] : numero
  end

  def equals_to_filter_string(filter_operator, current_index)
    return super if @filter_values["value_#{current_index}"].is_a?(Array)

    return "= :value_#{current_index}" if filter_operator == 'equal_to'

    "!= :value_#{current_index}"
  end
end
