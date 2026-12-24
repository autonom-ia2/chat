# Faz valer o que a equipe resolveu (#4148), com a conversa travada pelo Carteira::ComAEquipe::Andar. -> a apólice de que se fala, ou nil.
class Carteira::ComAEquipe::Aplicar
  EQUIPE = Carteira::ComAEquipe

  def initialize(conversa, registro)
    @conversa = conversa
    @registro = registro
    @dados = registro.metadata.to_h
    @user = User.find_by(id: @dados['user'])
  end

  def call
    return reconhecer if @dados['cliente']
    return guardar if @dados['leitura']

    apolice = Carteira::Apolice.find_by(id: @dados['apolice'], account_id: @conversa.account_id) || recusar('seguro_sumiu')
    confirmar(apolice) if @dados['motivo'] == EQUIPE::CONFERIR
    apolice
  end

  private

  # Com ele, os outros desta ficha com o mesmo CPF.
  def confirmar(apolice)
    do_mesmo = Carteira::Apolice.where(account_id: apolice.account_id, contact_id: apolice.contact_id, dono_documento: apolice.dono_documento)
    [apolice, *(do_mesmo if apolice.dono_documento)].each { |uma| Carteira::SoPeloEmail.confirmar(uma, @user || @conversa) }
  end

  # O CPF fica na ficha dele, para ninguém precisar dizer de novo.
  def reconhecer
    cliente = EQUIPE::Clientes.new(@conversa).achar(@dados['cliente']) || recusar('cliente_sumiu')
    documento = EQUIPE::Documento.da_equipe(@dados['origem']) || cliente.documento || recusar('documento_obrigatorio')
    documentos = Relacionamentos::Documentos.new(@conversa.account)
    documentos.guardar(cliente.dono, documento) if documentos.ler(cliente.dono).nil?
    por_o_dono(cliente.apolices, documento)
    EQUIPE::Reconhecido.new(@conversa).reconhecer!(documento)
    cliente.apolices.find { |apolice| apolice.dono_documento == documento }
  end

  # Só na ficha em que os outros seguros são todos dele: senão, o que está sem dono pode ser de outra pessoa.
  def por_o_dono(apolices, documento)
    return unless (apolices.filter_map(&:dono_documento) - [documento]).empty?

    apolices.each { |apolice| Carteira::Coberturas.gravar(apolice, dono_documento: documento) if apolice.dono_documento.nil? }
  end

  # O seguro que ficou noutra ficha só aparece para este número pelo CPF dele.
  def guardar
    item = Carteira::DeFora.item_da(@conversa.contact, @dados['leitura']) || recusar('leitura_expirou')
    lido = EQUIPE::SeguroLido.new(@conversa, item)
    documento = Carteira::DonoDoSeguro.canonico(lido.certo('segurado_documento'))
    apolice = lido.guardar!(user: @user)
    return apolice if apolice.contact_id == @conversa.contact_id

    por_o_dono([apolice], documento) if documento
    EQUIPE::Reconhecido.new(@conversa).reconhecer!(apolice.dono_documento || recusar('documento_obrigatorio'))
    apolice
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
