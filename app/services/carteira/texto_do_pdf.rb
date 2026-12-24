# O texto inteiro do PDF da apólice, guardado ao lado dele (#4184). É onde o agente procura o que não está na lista das coberturas
# (Carteira::Coberturas::Procura): "entrou água de enchente, cobre?", "que dia vence a parcela?".
#
# ONDE FICA: é um anexo do próprio arquivo do PDF (config/initializers/carteira_texto_da_apolice.rb), e some com ele na troca do PDF, na
# exclusão da pessoa e na da conta. Só se chega a ele pelo seguro que tem o PDF. O texto tem dado do cliente: não vai para log nem para JSON.
#
# QUANDO É TIRADO: na leitura do PDF (Carteira::LerCoberturasJob). O PDF lido antes disto não o tem: o digitado é tirado na hora em que o
# cliente pergunta (`na_hora`), e o escaneado, no job, com o agente dizendo que já responde.
module Carteira::TextoDoPdf
  TIPO = 'application/json'.freeze
  PAGINAS = 'paginas'.freeze
  # O que cabe enquanto o cliente espera a resposta. O texto digitado sai em milissegundos por página; a folha escaneada leva de 1 a 2
  # segundos no OCR, e só no turno da volta, que já é a espera, ela é lida ali.
  NO_TURNO = { paginas: 120, escaneadas: 0 }.freeze
  NA_VOLTA = { paginas: 120, escaneadas: 12 }.freeze

  # A folha que o OCR não leu pode ter sido só a máquina cheia: no pedido seguinte do cliente, passado este tempo, tenta-se de novo.
  FALHAS = 'falhas'.freeze
  OUTRA_VEZ = 1.hour
  VEZES_NO_OCR = 3

  Texto = Struct.new(:paginas, :inteiro) do
    include Carteira::Leitor::Reservado
  end

  module_function

  # Já foi tirado, nem que o PDF não tenha nada escrito? O que ficou com página sem ler, por falha do OCR, é tirado de novo.
  def tem?(apolice) = guardado?(apolice) && !vale_tirar_de_novo?(anexo(apolice).blob)

  def guardado?(apolice) = apolice.pdf.attached? && anexo(apolice).attached?
  private_class_method :guardado?

  def vale_tirar_de_novo?(texto)
    texto.metadata[FALHAS].to_i.between?(1, VEZES_NO_OCR - 1) && texto.created_at < OUTRA_VEZ.ago
  end
  private_class_method :vale_tirar_de_novo?

  # Há onde procurar?
  def serve?(apolice) = tem?(apolice) && anexo(apolice).blob.metadata[PAGINAS].to_i.positive?

  # -> Texto (as páginas são as de Carteira::Leitor::Paginas), ou nil.
  def de(apolice)
    return unless serve?(apolice)

    guardado = JSON.parse(anexo(apolice).download)
    paginas = guardado[PAGINAS].map { |pagina| Carteira::Leitor::Paginas::Pagina.new(numero: pagina['numero'], texto: pagina['texto']) }
    Texto.new(paginas, guardado['inteiro'] == true)
  rescue ActiveStorage::FileNotFoundError
    nil
  end

  # Tira e guarda, com todas as páginas (no job).
  def tirar(apolice) = guardar(apolice, nil)

  # No meio da conversa, só quando cabe no turno. volta: o turno em que o agente volta com a resposta.
  def na_hora(apolice, volta: false)
    guardar(apolice, volta ? NA_VOLTA : NO_TURNO) if apolice.pdf.attached? && !tem?(apolice)
  rescue ActiveStorage::FileNotFoundError
    nil
  end

  def anexo(apolice) = apolice.pdf.blob.texto_da_apolice
  private_class_method :anexo

  def guardar(apolice, no_turno)
    arquivo = apolice.pdf.blob_id
    lido = ler(apolice, no_turno)
    return if lido.nil?

    dados = { PAGINAS => lido[PAGINAS].size, FALHAS => (falhas_de(apolice) + 1 if lido['ocr_falhou']) }.compact
    texto = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(lido.to_json), filename: "apolice-#{apolice.id}.json", content_type: TIPO,
                                                   identify: false, metadata: dados)
    guardou = ligar(apolice, arquivo, texto)
  ensure
    texto&.purge unless guardou
  end
  private_class_method :guardar

  def falhas_de(apolice) = guardado?(apolice) ? anexo(apolice).blob.metadata[FALHAS].to_i : 0
  private_class_method :falhas_de

  # Com o seguro travado: enquanto o texto era tirado, o PDF pode ter sido trocado, e o texto dele não fica para trás.
  def ligar(apolice, arquivo, texto)
    apolice.with_lock { apolice.pdf.attached? && apolice.pdf.blob_id == arquivo && anexo(apolice).attach(texto) }
  rescue ActiveRecord::RecordNotFound
    false
  end
  private_class_method :ligar

  # O PDF que não abre não tem texto: fica guardado assim, e ninguém o tira de novo.
  def ler(apolice, no_turno)
    apolice.pdf.open { |arquivo| Carteira::Leitor::Paginas.new(arquivo.path, ocr: true).inteiras(no_turno: no_turno) }
  rescue Carteira::Leitor::Paginas::Ilegivel
    { PAGINAS => [], 'inteiro' => false }
  end
  private_class_method :ler
end
