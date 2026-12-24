# Faz valer o que a equipe resolveu (#4148), com a conversa travada pelo Carteira::ComAEquipe::Andar. -> a apólice de que se fala, ou nil.
class Carteira::ComAEquipe::Aplicar
  EQUIPE = Carteira::ComAEquipe

  def initialize(conversa, registro)
    @conversa = conversa
    @registro = registro
    @dados = registro.metadata.to_h
    @user = User.find_by(id: @dados['user'])
  end

  # O PDF da conversa é baixado antes da trava, e fica aberto até a gravação fechar.
  def com_o_pdf
    return yield if @dados['anexo'].nil? || @dados['aplicado']

    EQUIPE::PdfDaConversa.new(@conversa, user: @user).abrir(@dados['anexo']) do |pdf|
      @pdf = pdf
      yield
    end
  end

  def call
    return reconhecer if @dados['cliente']
    return guardar if @dados['leitura']

    apolice = Carteira::Apolice.find_by(id: @dados['apolice'], account_id: @conversa.account_id) || recusar('seguro_sumiu')
    confirmar(apolice) if @dados['motivo'] == EQUIPE::CONFERIR
    resolver_o_pdf(apolice)
    apolice
  end

  private

  # Com ele, os outros desta ficha com o mesmo CPF.
  def confirmar(apolice)
    do_mesmo = Carteira::Apolice.where(account_id: apolice.account_id, contact_id: apolice.contact_id, dono_documento: apolice.dono_documento)
    [apolice, *(do_mesmo if apolice.dono_documento)].uniq.each { |uma| Carteira::SoPeloEmail.confirmar(uma, @user || @conversa) }
    anotar(apolice)
  end

  # O CPF fica na ficha dele, para ninguém precisar dizer de novo.
  def reconhecer
    cliente = EQUIPE::Clientes.new(@conversa).achar(@dados['cliente']) || recusar('cliente_sumiu')
    documento = EQUIPE::Documento.da_equipe(@dados['origem'], @dados['cliente']) || cliente.documento || recusar('documento_obrigatorio')
    documentos = Relacionamentos::Documentos.new(@conversa.account)
    documentos.guardar(cliente.dono, documento) if documentos.ler(cliente.dono).nil?
    por_o_dono(cliente.apolices, documento, visto: @dados['visto'])
    reconhecer_o_numero(documento)
    o_seguro_de(cliente, documento)
  end

  def o_seguro_de(cliente, documento)
    cliente.apolices.find { |apolice| apolice.dono_documento == documento }.tap { |apolice| anotar(apolice) if apolice }
  end

  # O que foi confirmado, ou o que entra no lugar do que falta.
  def resolver_o_pdf(apolice)
    Carteira::Pdf::DesteSeguro.confirmar(apolice, user: @user, arquivo: @dados['arquivo']) if @dados['arquivo']
    Carteira::Pdf.new(apolice, user: @user).guardar(@pdf) if @pdf && EQUIPE.falta_no_pdf?(@dados['motivo'], apolice)
  end

  # Quem disse de quem é o seguro fica na história dele.
  def anotar(apolice)
    apolice.eventos.create!(tipo: 'cliente_confirmado', quando: Time.current, user: @user)
  end

  # Só na ficha em que os outros seguros são todos dele: senão, o que está sem dono pode ser de outra pessoa.
  def por_o_dono(apolices, documento, visto:)
    return unless (apolices.filter_map(&:dono_documento) - [documento]).empty?

    sem_duvida(apolices, visto).each { |apolice| Carteira::Coberturas.gravar(apolice, dono_documento: documento) if apolice.dono_documento.nil? }
  end

  # O que chegou à ficha só pelo e-mail continua em dúvida. Quando todos chegaram assim, vale o que a equipe viu ao escolher (`visto`, o id).
  def sem_duvida(apolices, visto)
    certos = Carteira::SoPeloEmail.fora_dos(Carteira::Apolice.where(id: apolices.map(&:id))).ids
    apolices.select { |apolice| certos.include?(apolice.id) }.presence || apolices.select { |apolice| apolice.id == visto }
  end

  # O CPF que está no PDF passa a valer para o número: é por ele que o agente vê o seguro que ficou noutra ficha, e o da ficha que não
  # basta sozinha (Carteira::FichaDoNumero). O do PDF de outra pessoa, que a equipe disse ser deste cliente, não vale: traria os outros
  # seguros dela.
  def guardar
    item = Carteira::DeFora.item_da(@conversa.contact, @dados['leitura']) || recusar('leitura_expirou')
    lido = EQUIPE::SeguroLido.new(@conversa, item)
    recusar('documento_obrigatorio') if lido.na_ficha_de_outro

    dele = !lido.de_outra_pessoa?
    documento = lido.documento
    apolice = lido.guardar!(user: @user)
    if documento && dele
      por_o_dono([apolice], documento, visto: apolice.id) unless apolice.contact_id == @conversa.contact_id
      reconhecer_o_numero(documento)
    end
    apolice
  end

  # Só o número de quem perguntou, que é o que a equipe viu (#4147).
  def reconhecer_o_numero(documento)
    EQUIPE::Reconhecido.new(@conversa).reconhecer!(documento) unless EQUIPE.outro_numero?(@conversa, @registro)
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
