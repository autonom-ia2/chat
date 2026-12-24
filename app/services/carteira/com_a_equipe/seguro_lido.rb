# O PDF do seguro que faltava, já lido (#4148; Carteira::DeFora::Ler, uma leitura de um item só com o cliente da conversa). Diz o que
# falta para guardar, se está no nome de outra pessoa, e guarda pelo gravador único (Carteira::Guardar), como qualquer PDF.
#
# O seguro que já está na ficha de outra pessoa fica nela: o agente passa a mostrá-lo a este número pelo CPF que está no PDF. Só quando o
# PDF prova que ele é deste cliente (`na_ficha_de_outro`): o CPF traz junto os outros seguros daquela pessoa.
class Carteira::ComAEquipe::SeguroLido
  # campo da tela => nome do leitor
  CAMPOS = { 'tipo' => 'tipo', 'seguradora' => 'seguradora', 'termina' => 'fim_vigencia' }.freeze

  delegate :certo, to: :@lido

  def initialize(conversa, item)
    @conversa = conversa
    @pessoa = conversa.contact
    @item = item
    @lido = Carteira::ItemLido.new(item)
  end

  def faltam = CAMPOS.reject { |_campo, nome| certo(nome).present? }.keys

  # Sem nome no PDF, quem o escolheu na conversa já disse de quem ele é, a não ser que o CPF dele tenha seguro na ficha de outra pessoa.
  def de_outra_pessoa?
    return true if outro_documento?
    return false if documento && dela

    nome = certo('segurado_nome')
    nome.present? ? !Carteira::NomeDoSegurado.combina?(@pessoa.name, nome) : documento_noutra_ficha?
  end

  def outro_documento? = documento.present? && dela.present? && documento != dela

  # O CPF ou o CNPJ que está no PDF, ou nil.
  def documento = Carteira::DonoDoSeguro.canonico(certo('segurado_documento'))

  # Já está na ficha de outra pessoa, e o PDF não prova que é deste cliente. -> a apólice, ou nil.
  def na_ficha_de_outro
    achada = o_que_ja_existe
    achada unless achada.nil? || (documento && [nil, documento].include?(achada.dono_documento) && !de_outra_pessoa?)
  end

  # campos: os que faltavam, da tela.
  def completar!(campos)
    novos = faltam.index_with { |campo| valor(campo, campos[campo].to_s.strip) }
    @item.update!(**@lido.com(novos.transform_keys { |campo| CAMPOS.fetch(campo) }))
  end

  # campos: os que `completar!` escreveu.
  def descompletar!(campos) = @item.update!(**@lido.sem(campos.map { |campo| CAMPOS.fetch(campo) }))

  # -> a apólice.
  def guardar!(user:)
    apolice = o_que_ja_existe || novo(user)
    passar_o_pdf(apolice, user)
    @item.leitura.destroy!
    apolice
  end

  private

  def dela
    return @dela if defined?(@dela)

    @dela = Carteira::ComAEquipe::Reconhecido.new(@conversa).documento_da_pessoa
  end

  def documento_noutra_ficha?
    documento.present? && Carteira::Apolice.where(account_id: @pessoa.account_id, dono_documento: documento).where.not(contact_id: @pessoa.id).exists?
  end

  def valor(campo, texto)
    recusar("falta_#{campo}") if texto.empty?
    recusar('tipo_desconhecido') if campo == 'tipo' && Carteira::Apolice::TIPOS.exclude?(texto)
    recusar('texto_longo') if texto.length > Carteira::DeFora::Guardar::CORRETORA_MAXIMO
    campo == 'termina' ? fim(Date.iso8601(texto)) : texto
  rescue Date::Error
    recusar('data_invalida')
  end

  def fim(data)
    comeca = certo('inicio_vigencia')
    recusar('termina_antes') if comeca && data < Date.iso8601(comeca.to_s)
    data.iso8601
  end

  def o_que_ja_existe
    achada = Carteira::Termo.achar(@pessoa.account_id, Carteira::Guardar::Dados.call(@lido.dados_da_apolice))
    achada if achada.is_a?(Carteira::Apolice) && achada.contact_id != @pessoa.id
  end

  # Com outro CPF no PDF, a equipe disse que ele é deste cliente: vale o CPF dele, ou o agente não o acharia por este número.
  def novo(user)
    Carteira::Guardar.new(@pessoa.account, origem: 'pdf', user: user)
                     .call(@lido.dados_da_apolice, contato: @pessoa, documento: outro_documento? ? dela : documento).apolice
  end

  def passar_o_pdf(apolice, user)
    return if apolice.pdf.attached?

    arquivo = @item.pdf.blob
    arquivo.update!(filename: "apolice-#{apolice.id}.pdf")
    apolice.pdf = arquivo
    apolice.save!
    ja_conferido(apolice, arquivo) if outro_documento?
    @item.pdf.detach
    apolice.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, user: user)
  end

  # A equipe já disse que o PDF com outro CPF é deste cliente: não se pergunta de novo.
  def ja_conferido(apolice, arquivo)
    marca = { 'usar' => Carteira::Pdf::Conferencia::CERTO, 'outro_documento' => true }
    Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.conferido(arquivo.id, marca))
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
