# O toque de quem resolve (#4148). `evento` é o passo que a tela mostrava: se outra pessoa já andou com ele, a recusa é `mudou` e a tela
# relê. Aqui nada muda no seguro nem na ficha: quem aplica é o Carteira::ComAEquipeJob, depois do prazo do "Desfazer".
#
# Recusas (CustomExceptions::CarteiraRecusa): `mudou`, `pedido_invalido`, `cliente_sumiu`, `documento_invalido` e as de
# Carteira::DeFora::Ler, Carteira::ComAEquipe::SeguroLido e Carteira::ComAEquipe::PdfDaConversa.
class Carteira::ComAEquipe::Resolver
  EQUIPE = Carteira::ComAEquipe
  # acao => os motivos em que ela cabe
  CABE = {
    'cliente' => [EQUIPE::QUEM], 'confirmar' => [EQUIPE::CONFERIR, EQUIPE::PDF_NAO_CONFIRMADO],
    'nao_e' => [EQUIPE::CONFERIR, EQUIPE::PDF_NAO_CONFIRMADO],
    'ler' => [EQUIPE::QUEM, EQUIPE::SEM_SEGURO], 'completar' => [EQUIPE::FALTA_DADO], 'anexar' => [EQUIPE::SEM_PDF, EQUIPE::PDF_DE_OUTRO],
    'pronto' => EQUIPE::DO_PDF
  }.freeze
  SEM_DADOS = %w[confirmar nao_e desfazer tentar].freeze
  # O que o "Desfazer" devolve.
  DO_PASSO = %w[motivo apolice leitura dono_confirmado].freeze

  def initialize(conversa, user:, evento:)
    @conversa = conversa
    @user = user
    @evento = evento.to_i
  end

  # dados: 'cliente' e 'documento'; 'visto' (o que a tela mostrou: o id do seguro do cliente, ou o do PDF a confirmar); 'arquivo' ou
  # 'anexo_id'; 'campos'; 'nova' (só de Carteira::ComAEquipe::PdfResolvido).
  def call(acao, dados = {})
    # Fora da trava: copia o arquivo.
    leitura = Carteira::DeFora::Ler.new(@conversa.contact, user: @user).call(**dados.slice('arquivo', 'anexo_id').symbolize_keys) if acao == 'ler'
    @conversa.with_lock { agir(acao, dados, leitura) }
  rescue StandardError
    leitura&.destroy!
    raise
  end

  private

  def agir(acao, dados, leitura)
    @estado = EQUIPE::Estado.new(@conversa)
    @registro = @estado.registro
    @visto = dados['visto'].to_i
    recusar('mudou') unless @registro&.id == @evento
    conferir_se_cabe(acao) if CABE.key?(acao)
    resolver(acao, dados, leitura)
  end

  def conferir_se_cabe(acao)
    recusar('mudou') unless @estado.passo == EQUIPE::PEDINDO && CABE[acao].include?(@estado.motivo)
  end

  def resolver(acao, dados, leitura)
    case acao
    when 'cliente' then escolher(dados['cliente'], dados['documento'])
    when 'ler' then andar(EQUIPE::LENDO, leitura: leitura.id, dono_confirmado: nil, completou: nil)
    when 'anexar' then anexar(dados['anexo_id'])
    when 'completar' then completar(dados['campos'].to_h)
    when 'pronto' then pronto(dados['nova'])
    when *SEM_DADOS then send(acao)
    else recusar('pedido_invalido')
    end
  end

  def escolher(ref, texto)
    cliente = EQUIPE::Clientes.new(@conversa).achar(ref) || recusar('cliente_sumiu')
    EQUIPE::Documento.lembrar_o_da_equipe(origem, cliente.ref, digitado(cliente, texto)) if cliente.documento.nil?
    andar(EQUIPE::PRONTO, cliente: cliente.ref, visto: @visto)
  end

  # O CPF da pessoa ou o CNPJ da empresa. Na ficha com seguros de mais de um dono, é o de um deles.
  def digitado(cliente, texto)
    numero = Relacionamentos::NumeroDeDocumento.new(texto)
    donos = cliente.apolices.filter_map(&:dono_documento)
    recusar('documento_invalido') unless numero.valido? && numero.cpf? != cliente.empresa? && (donos.empty? || donos.include?(numero.canonico))
    numero.canonico
  end

  def confirmar
    recusar('mudou') unless @estado.vale?
    return este_pdf if @estado.motivo == EQUIPE::PDF_NAO_CONFIRMADO
    return andar(EQUIPE::PRONTO, dono_confirmado: true) if @estado.item.nil? || lido.faltam.empty?

    EQUIPE.seguir(@registro, EQUIPE::PEDINDO, motivo: EQUIPE::FALTA_DADO, dono_confirmado: true, volta: nil)
  end

  # Só o PDF que ela abriu: outro pode ter entrado no lugar.
  def este_pdf
    recusar('mudou') unless @visto == @estado.pdf
    andar(EQUIPE::PRONTO, arquivo: @visto)
  end

  # O PDF era de outra pessoa, ou não é só deste seguro: falta o certo. O seguro que já estava na ficha: falta saber quem é o cliente.
  def nao_e
    novo = { motivo: @estado.item ? EQUIPE::SEM_SEGURO : EQUIPE::QUEM, apolice: nil, leitura: nil }
    novo = { motivo: EQUIPE::PDF_DE_OUTRO } if @estado.motivo == EQUIPE::PDF_NAO_CONFIRMADO
    EQUIPE.seguir(@registro, EQUIPE::PEDINDO, volta: deste_passo, **novo)
  end

  def completar(campos)
    recusar('mudou') if @estado.item.nil?
    faltavam = lido.faltam
    lido.completar!(campos)
    andar(EQUIPE::PRONTO, completou: faltavam)
  end

  # Um PDF desta conversa, para o seguro que já está na carteira.
  def anexar(anexo_id)
    recusar('mudou') unless @estado.vale?
    anexo = EQUIPE::PdfDaConversa.new(@conversa, user: @user).achar!(anexo_id)
    andar(EQUIPE::PRONTO, anexo: anexo.id, cliente: nil, leitura: nil)
  end

  # O PDF foi guardado, ou conferido, na tela dele, que tem o próprio "Desfazer". nova: o seguro da renovação, que ficou com o PDF.
  def pronto(nova = nil)
    recusar('mudou') if @estado.vale?
    if [EQUIPE::SEM_PDF, EQUIPE::PDF_DE_OUTRO].include?(@estado.motivo) && Carteira::Pdf::Conferencia.aviso(@estado.apolice)
      return EQUIPE.seguir(@registro, EQUIPE::PEDINDO, motivo: EQUIPE::PDF_DIFERENTE, volta: nil)
    end

    andar(EQUIPE::PRONTO, aplicado: true, **{ apolice: nova }.compact)
  end

  def desfazer
    recusar('mudou') unless @estado.pode_desfazer?
    lido.descompletar!(@registro.metadata['completou']) if @estado.item && @registro.metadata['completou']
    EQUIPE.seguir(@registro, EQUIPE::PEDINDO, **DO_PASSO.index_with { nil }, **@registro.metadata['volta'].to_h,
                  cliente: nil, anexo: nil, arquivo: nil, completou: nil, volta: nil)
  end

  # O PDF que ainda não virou seguro passa de novo pela conferência da leitura.
  def tentar
    recusar('mudou') unless @estado.estado == EQUIPE::FALHOU
    por_ler = @estado.item && !@registro.metadata['aplicado']
    andar(por_ler ? EQUIPE::LENDO : EQUIPE::PRONTO, volta: nil)
  end

  def andar(passo, **dados)
    novo = EQUIPE.seguir(@registro, passo, nao_leu: nil, user: @user&.id, com: @conversa.assignee_id.to_i, volta: deste_passo, **dados)
    ActiveRecord.after_all_transactions_commit { Carteira::ComAEquipeJob.set(wait: EQUIPE::PARA_DESFAZER).perform_later(novo.id) }
    novo
  end

  def deste_passo = @registro.metadata.slice(*DO_PASSO)

  def origem = @registro.metadata['origem'] || @registro.id

  def lido = EQUIPE::SeguroLido.new(@conversa, @estado.item)

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
