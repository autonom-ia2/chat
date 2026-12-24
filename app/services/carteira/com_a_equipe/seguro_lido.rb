# O PDF do seguro que faltava, já lido (#4148; Carteira::DeFora::Ler, uma leitura de um item só com o cliente da conversa). Diz o que
# falta para guardar, se está no nome de outra pessoa, e guarda pelo gravador único (Carteira::Guardar), como qualquer PDF.
#
# O seguro que já está na ficha de outra pessoa fica nela: o agente passa a mostrá-lo a este número pelo CPF que está no PDF.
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

  # Sem nome nem CPF no PDF, quem o escolheu na conversa já disse de quem ele é.
  def de_outra_pessoa?
    dele = Carteira::DonoDoSeguro.canonico(certo('segurado_documento'))
    dela = Carteira::ComAEquipe::Reconhecido.new(@conversa).documento_da_pessoa
    return dele != dela if dele && dela

    certo('segurado_nome').present? && !Carteira::NomeDoSegurado.combina?(@pessoa.name, certo('segurado_nome'))
  end

  # campos: os que faltavam, da tela.
  def completar!(campos)
    novos = faltam.index_with { |campo| valor(campo, campos[campo].to_s.strip) }
    @item.update!(**@lido.com(novos.transform_keys { |campo| CAMPOS.fetch(campo) }))
  end

  # -> a apólice.
  def guardar!(user:)
    apolice = o_que_ja_existe || novo(user)
    passar_o_pdf(apolice, user)
    @item.leitura.destroy!
    apolice
  end

  private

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

  def novo(user)
    Carteira::Guardar.new(@pessoa.account, origem: 'pdf', user: user)
                     .call(@lido.dados_da_apolice, contato: @pessoa, documento: certo('segurado_documento')).apolice
  end

  def passar_o_pdf(apolice, user)
    return if apolice.pdf.attached?

    arquivo = @item.pdf.blob
    arquivo.update!(filename: "apolice-#{apolice.id}.pdf")
    apolice.pdf = arquivo
    apolice.save!
    @item.pdf.detach
    apolice.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, user: user)
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
