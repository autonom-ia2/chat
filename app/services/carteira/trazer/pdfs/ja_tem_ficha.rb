# O segurado de um PDF com CPF ou CNPJ que não está em nenhuma ficha (#4148): antes de criar outra, a ficha em que a corretora já o
# tem. Nesta ordem:
# 1. a do seguro que já está na carteira: a mesma seguradora, o mesmo número e o mesmo termo (Carteira::Termo, a regra do gravador);
# 2. a de outro seguro do mesmo documento (Carteira::DonoDoSeguro);
# 3. a que tem o nome completo dele e o telefone ou o e-mail que está no PDF, mesmo sem ninguém ter confirmado o contato: o corretor
#    da página não tem o nome do segurado. O telefone ou o e-mail sozinho não serve: a família usa um só. Vale também no lugar da 2
#    quando a 2 só acha uma ficha com dúvida.
# Em todas, a ficha não pode ter outro documento do mesmo tipo; na 3, nem seguro de outro documento.
#
# Sem CPF nem CNPJ lido, só a 1 serve, e só com o nome do segurado igual ao da ficha (#4222): o PDF que entrou por conferir com o
# cadastro (Carteira::Leitor::DoCadastro) é de um seguro que já está na carteira.
#
# A ficha achada não é alterada: o documento fica no seguro que entra, e a regra 2 a acha da próxima vez.
#
# `duvida`: quem liga a ficha ao segurado é só o e-mail, que qualquer um informa numa conversa, ou um seguro guardado numa ficha com
# outro nome (a planilha pode ter posto o seguro na ficha de quem paga). O seguro entra nela, e o agente não o mostra só pelo número
# (Carteira::SoPeloEmail).
class Carteira::Trazer::Pdfs::JaTemFicha
  Achada = Struct.new(:pessoa, :duvida, keyword_init: true)

  def initialize(account)
    @account = account
    @documentos = Relacionamentos::Documentos.new(account)
  end

  # lido: Carteira::ItemLido. -> Achada, com `pessoa` nil quando ninguém é ele.
  def achar(lido)
    ler(lido)
    achada = pelo_seguro || sem_duvida(pelo_documento, pelo_nome_e_contato) if @documento
    achada || Achada.new(pessoa: nil, duvida: false)
  end

  # Só pela regra 1. -> Achada, ou nil.
  def pelo_proprio_seguro(lido)
    ler(lido)
    @documento ? pelo_seguro : pelo_seguro_e_nome
  end

  # Só pela regra 2. -> Achada, ou nil.
  def por_outro_seguro(lido)
    ler(lido)
    pelo_documento if @documento
  end

  private

  def sem_duvida(*achadas) = achadas.compact.min_by { |achada| achada.duvida ? 1 : 0 }

  def ler(lido)
    @lido = lido
    @documento = Carteira::DonoDoSeguro.canonico(lido.certo('segurado_documento'))
  end

  def da_conta = Carteira::Apolice.where(account_id: @account.id)

  def pelo_seguro
    seguro = o_seguro
    return if seguro.nil? || [nil, @documento].exclude?(seguro.dono_documento)

    do_seguro(seguro) if cabe?(seguro.contact)
  end

  def pelo_seguro_e_nome
    seguro = o_seguro
    do_seguro(seguro) if seguro && nome.present? && mesmo_nome?(seguro.company || seguro.contact)
  end

  def o_seguro
    seguro = dados && Carteira::Termo.achar(@account.id, dados)
    seguro unless seguro == Carteira::Termo::AMBIGUO
  end

  def dados
    Carteira::Guardar::Dados.call(@lido.dados_da_apolice)
  rescue ArgumentError
    nil
  end

  # O mais novo; o que chegou à ficha só pelo e-mail, só quando não há outro.
  def pelo_documento
    seguros = da_conta.where(dono_documento: @documento).includes(:contact).order(id: :desc).select { |seguro| cabe?(seguro.contact) }
    seguro = seguros.find { |um| !Carteira::SoPeloEmail.chegou_assim?(um) } || seguros.first
    do_seguro(seguro) if seguro
  end

  def do_seguro(seguro)
    ficha_de_outro = !Carteira::NomeDoSegurado.combina?(seguro.contact.name, nome)
    Achada.new(pessoa: seguro.contact, duvida: ficha_de_outro || Carteira::SoPeloEmail.chegou_assim?(seguro))
  end

  def pelo_nome_e_contato
    return unless nome_completo?

    [[pelo_telefone, false], [pelo_email, true]].each do |pessoa, duvida|
      return Achada.new(pessoa: pessoa, duvida: duvida) if pessoa && mesmo_nome?(pessoa) && cabe?(pessoa) && sem_seguro_de_outro?(pessoa)
    end
    nil
  end

  def nome = @lido.certo('segurado_nome').to_s

  def nome_completo? = palavras(nome).many?

  # Palavra por palavra: "Ana Bela" e "Anabela" podem ser duas pessoas.
  def mesmo_nome?(pessoa) = palavras(pessoa.name) == palavras(nome)

  def palavras(texto) = Carteira::NomeDoSegurado.palavras(texto)

  def pelo_telefone
    numero = Crm::BookingV2::PhoneLookup.normalize(@lido.valor('segurado_telefone'))
    Crm::BookingV2::PhoneLookup.find_contact(account: @account, e164: numero)
  end

  def pelo_email
    email = @lido.valor('segurado_email').to_s.strip.downcase
    @account.contacts.where('LOWER(contacts.email) = ?', email).order(:id).first if email.present?
  end

  def cabe?(pessoa)
    tipo = Relacionamentos::NumeroDeDocumento.guardado(@documento).tipo
    [nil, @documento].include?(@documentos.ler(pessoa, tipo: tipo)&.valor)
  end

  def sem_seguro_de_outro?(pessoa)
    da_conta.where(contact_id: pessoa.id).where.not(dono_documento: [nil, @documento]).none?
  end
end
