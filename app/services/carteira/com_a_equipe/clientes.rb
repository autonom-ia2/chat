# "Quem é este cliente?" (#4148): quem tem seguro atual na carteira, pelo nome, pelo telefone, pelo CPF inteiro ou pela placa. Sem termo,
# os parecidos: de quem é o CPF ou a placa que ele mandou ao agente, e depois quem tem o nome dele. O segurado pode ser uma pessoa ou, no
# Enterprise, uma empresa.
#
# `falta_documento`: ninguém tem o CPF dele, nem a ficha, nem o seguro, nem a conversa. Só aí a tela o pede.
class Carteira::ComAEquipe::Clientes
  MAXIMO = 5
  # Do CPF ou do CNPJ, só o final vai para a tela: dá para conferir com o cliente sem mostrar o número.
  FINAL = 4
  PESSOA = 'pessoa'.freeze
  EMPRESA = 'empresa'.freeze
  Cliente = Struct.new(:ref, :dono, :apolices, :documento, :da_ficha, keyword_init: true) do
    def empresa? = ref.start_with?(EMPRESA)

    # Só ele disse este CPF, na conversa: nem a ficha nem o seguro o confirmam.
    def so_da_conversa? = documento.present? && documento != da_ficha && apolices.map(&:dono_documento).exclude?(documento)
  end

  # "pessoa:12" ou "empresa:5".
  def self.ref_da(apolice)
    apolice.company_id ? "#{EMPRESA}:#{apolice.company_id}" : "#{PESSOA}:#{apolice.contact_id}"
  end

  def initialize(conversa)
    @conversa = conversa
    @account = conversa.account
  end

  # -> { clientes: [Cliente], ha_mais: }
  def buscar(termo, parecidos: [])
    refs = termo.present? ? refs_de(achadas(termo)) : (Array(parecidos) + refs_de(com_o_nome_dele)).uniq
    { clientes: refs.first(MAXIMO).filter_map { |ref| achar(ref) }, ha_mais: refs.size > MAXIMO }
  end

  # -> Cliente, ou nil quando ele não tem seguro atual nesta conta.
  def achar(ref)
    tipo, id = ref.to_s.split(':', 2)
    coluna = { PESSOA => { contact_id: id, company_id: nil }, EMPRESA => { company_id: id } }[tipo]
    apolices = coluna && id.present? ? atuais.where(**coluna).order(fim_vigencia: :desc, id: :desc).to_a : []
    return if apolices.empty?

    dono = tipo == EMPRESA ? apolices.first.company : apolices.first.contact
    da_ficha = Relacionamentos::Documentos.new(@account).ler(dono)&.valor
    Cliente.new(ref: ref.to_s, dono: dono, apolices: apolices, documento: documento_de(dono, apolices, da_ficha), da_ficha: da_ficha)
  end

  private

  def atuais
    Carteira::Apolice.where(account_id: @account.id, fim_vigencia: Carteira::SegurosParaOAgente.desde(@account)..)
  end

  def com_nomes
    atuais.joins(:contact).joins('LEFT JOIN companies ON companies.id = carteira_apolices.company_id')
  end

  def achadas(termo)
    por_texto = Relacionamentos::Busca.new(termo).aplicar(com_nomes, textos: %w[contacts.name companies.name], numeros: %w[contacts.phone_number])
    achadas = atuais.where(id: por_texto.select(:id))
    placa = Carteira::ClienteDoNumero.placa(termo)
    achadas = achadas.or(atuais.where(placa: placa)) if Carteira::DadosDoSegurado.placa?(placa)
    documento = Carteira::DonoDoSeguro.canonico(termo)
    documento ? achadas.or(do_documento(documento)) : achadas
  end

  def do_documento(documento)
    pessoas, empresas = Relacionamentos::Documentos.new(@account).donos(documento).partition { |dono| dono.is_a?(Contact) }
    atuais.where(dono_documento: documento).or(atuais.where(contact_id: pessoas.map(&:id), company_id: nil))
          .or(atuais.where(company_id: empresas.map(&:id)))
  end

  def com_o_nome_dele
    # Sem letra, o nome é o próprio número.
    nome = @conversa.contact.name.to_s
    return atuais.none if nome.downcase == nome.upcase

    atuais.where(id: Relacionamentos::Busca.new(nome).aplicar(com_nomes, textos: %w[contacts.name companies.name], numeros: []).select(:id))
  end

  # Uma a mais que o MAXIMO diz que há mais.
  def refs_de(apolices)
    apolices.group(:company_id, Arel.sql('CASE WHEN company_id IS NULL THEN contact_id END'))
            .order(Arel.sql('MAX(fim_vigencia) DESC')).limit(MAXIMO + 1)
            .pluck(:company_id, Arel.sql('CASE WHEN company_id IS NULL THEN contact_id END'))
            .map { |empresa, pessoa| empresa ? "#{EMPRESA}:#{empresa}" : "#{PESSOA}:#{pessoa}" }
  end

  # O do cliente da conversa só serve para pessoa: ele manda o CPF dele, e não o CNPJ de uma empresa.
  def documento_de(dono, apolices, da_ficha)
    donos = apolices.filter_map(&:dono_documento).uniq
    return da_ficha if da_ficha && (donos.empty? || donos.include?(da_ficha))
    return donos.first if donos.one?

    do_cliente(dono, donos)
  end

  def do_cliente(dono, donos)
    documento = Carteira::ComAEquipe::Documento.do_cliente(@conversa)
    return if documento.nil? || !dono.is_a?(Contact) || !Relacionamentos::NumeroDeDocumento.guardado(documento).cpf?

    documento if donos.empty? || donos.include?(documento)
  end
end
