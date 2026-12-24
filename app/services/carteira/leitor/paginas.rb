# As páginas de um PDF que vão ao modelo (E6, #2899). Tira o texto de cada página sem IA e escolhe poucas: uma apólice
# de 160 páginas não manda 160 páginas ao modelo.
#
# A escolha é por valor exato, nunca por lista de palavras:
# 1. quando já se sabe quem é o segurado, as páginas em que os dígitos do CPF/CNPJ dele aparecem, e as vizinhas
#    imediatas de cada uma (a vigência e o prêmio costumam estar na página ao lado da que traz o CPF);
# 2. sem documento (ou se ele não aparece em nenhuma), as páginas em que o nome dele aparece, sem contar espaço, caixa,
#    acento e pontuação (Carteira::Chave);
# 3. sem nenhum dos dois, as primeiras páginas.
# Nunca mais que `maximo` páginas (MAXIMO), e de cada uma só os primeiros MAXIMO_POR_PAGINA caracteres. Com `seguintes`
# (#4030, as coberturas), o arquivo que cabe no teto vai inteiro; no maior, o que sobra do teto vai para as páginas depois da
# primeira do segurado e, sobrando ainda, para as de antes. Sem documento nem nome, vão as primeiras até o teto.
#
# OCR: só na página ESCOLHIDA que não tem texto, e só quando quem chama pede (`ocr: true`). Rasterizar e ler uma página
# leva segundos, então quem pede roda em job; dentro de uma requisição o OCR fica desligado e a página sem texto
# simplesmente não é lida. Reaproveita a rasterização e o OCR da base de conhecimento (Processors::Rasterizacao e
# Processors::Ocr, com os limites de recurso e de tempo deles) e o mesmo teto de pixels por página.
#
# Arquivo que não abre nunca levanta para quem chama com outro erro que não Ilegivel: caminho que não existe, arquivo
# maior que o teto, PDF com senha, truncado ou quebrado. O leitor de PDF lê entrada hostil e levanta de tudo com
# arquivo ruim (os erros dele, de entrada e saída, e até NoMethodError), por isso SÓ as duas chamadas a ele (abrir o
# arquivo e tirar o texto de uma página) pegam qualquer erro, e registram a classe do erro. O resto da classe não
# pega: erro nosso sobe.
#
# O texto das páginas é dado de cliente: não vai para log. O log leva só o número da página e a classe do erro.
class Carteira::Leitor::Paginas
  include Carteira::Leitor::Reservado

  # `tokens`: os pedaços do texto, para a conferência de valor (Carteira::Leitor::Tokens).
  Pagina = Struct.new(:numero, :texto, keyword_init: true) do
    def tokens
      @tokens ||= Carteira::Leitor::Tokens.new(texto)
    end

    # O texto é dado de cliente: não aparece em log nem em mensagem de erro.
    def inspect
      "#<#{self.class.name} numero=#{numero.inspect} caracteres=#{texto.to_s.length}>"
    end
    alias_method :to_s, :inspect

    def as_json(*)
      { 'numero' => numero }
    end
  end
  PROCESSADORES = Autonomia::Agents::Knowledge::Processors
  TOKENS = Carteira::Leitor::Tokens

  # O maior arquivo que o leitor abre: o limite de anexo que a carteira pratica para o PDF da apólice quando a
  # instalação não configura outro (Carteira::Pdf). Abrir um PDF maior que isso custa memória demais para um job.
  MAXIMO_DE_BYTES = Carteira::Pdf::LIMITE_PADRAO_MB.megabytes

  # Quantas páginas vão ao modelo, no máximo.
  MAXIMO = 6
  # Sem documento nem nome: as primeiras páginas, onde ficam os dados da apólice.
  PRIMEIRAS = 4
  # Até onde procurar o documento ou o nome. Ler o texto de uma página leva milissegundos.
  TETO_DE_BUSCA = 300
  # Uma página A4 cheia tem de 3 a 5 mil caracteres.
  MAXIMO_POR_PAGINA = 6_000
  # Abaixo disto a página "não tem texto" (escaneada ou só imagem): a mesma régua da base de conhecimento.
  MINIMO_DE_TEXTO = 20
  # Os comandos de desenho de uma página em branco. Uma linha de texto desenhada em curvas já passa disto.
  MAXIMO_DO_VERSO_EM_BRANCO = 200
  # Nome com menos letras que isto apareceria em qualquer página: não serve para escolher.
  MINIMO_DO_NOME = 5

  # O arquivo não existe, é grande demais, não é um PDF, ou o leitor de PDF não o entende (quebrado, com senha).
  class Ilegivel < StandardError; end

  # Quantas páginas o arquivo tem. Só depois de `escolhidas`.
  attr_reader :total

  # Alguma página escaneada ficou sem ler porque o OCR falhou (e não porque ela não tem texto). Só depois de `escolhidas`.
  def ocr_falhou? = @ocr_falhou == true

  def initialize(caminho, documento: nil, nome: nil, ocr: false, maximo: MAXIMO, seguintes: false) # rubocop:disable Metrics/ParameterLists
    @caminho = caminho.to_s
    @documento = TOKENS.digitos(documento)
    @nome = Carteira::Chave.seguradora(nome)
    @ocr = ocr
    @maximo = maximo
    @seguintes = seguintes
    @textos = {}
  end

  # As páginas escolhidas que têm texto (do próprio PDF ou do OCR), em ordem. Vazio: não há o que mandar ao modelo.
  def escolhidas
    @escolhidas ||= ler
  end

  # Nenhuma página traz um CPF ou CNPJ que não esteja nas que foram lidas (#4146). Só depois de `escolhidas`. Falso também quando não dá
  # para saber: página com algo desenhado e sem texto que ninguém leu, ou arquivo com mais páginas do que se procura.
  def sem_documento_de_fora?
    return false if @total > TETO_DE_BUSCA || alguma_desconhecida?

    ((0...@total).flat_map { |indice| documentos_em(texto(indice)) } - escolhidas.flat_map { |pagina| documentos_em(pagina.texto) }).empty?
  end

  private

  # Ninguém leu, e há algo nela que não é texto.
  def alguma_desconhecida?
    lidas = escolhidas.map { |pagina| pagina.numero - 1 }
    ((0...@total).to_a - lidas).any? { |indice| sem_texto?(texto(indice)) && !em_branco?(indice) }
  end

  # Sem texto, sem imagem e quase sem comando de desenho: o verso em branco.
  def em_branco?(indice)
    @paginas[indice].xobjects.empty? && @paginas[indice].raw_content.length < MAXIMO_DO_VERSO_EM_BRANCO
  rescue StandardError => e
    Rails.logger.warn("[carteira][leitor] pagina_ilegivel pagina=#{indice + 1} #{e.class}")
    false
  end

  def documentos_em(texto)
    TOKENS.new(texto).numeros.compact.select { |numero| Relacionamentos::NumeroDeDocumento.guardado(numero).valido? }
  end

  def ler
    abrir
    indices.filter_map do |indice|
      texto = texto_ou_ocr(indice)
      Pagina.new(numero: indice + 1, texto: texto.first(MAXIMO_POR_PAGINA)) unless sem_texto?(texto)
    end
  end

  # O tamanho é conferido antes de o leitor de PDF tocar no arquivo. As conferências daqui não têm resgate: erro
  # nosso nelas sobe. A única exceção é o tamanho (`grande_demais?`): o arquivo pode sumir entre conferir que existe e
  # medir.
  def abrir
    raise Ilegivel, 'nao_existe' unless File.file?(@caminho)
    raise Ilegivel, 'grande_demais' if grande_demais?
    raise Ilegivel, 'nao_e_pdf' unless PROCESSADORES::Rasterizacao.pdf?(@caminho)

    @paginas = paginas_do_pdf
    @total = @paginas.size
  end

  # O arquivo que sumiu (ou ficou sem permissão) entre o `File.file?` e a medida é ilegível, com a classe do erro.
  def grande_demais?
    File.size(@caminho) > MAXIMO_DE_BYTES
  rescue SystemCallError => e
    raise Ilegivel, e.class.name
  end

  def paginas_do_pdf
    require 'pdf-reader'
    PDF::Reader.new(@caminho).pages
  rescue StandardError => e
    # O registro leva a classe do erro, para um defeito do leitor de PDF não se esconder atrás de "PDF ilegível". Só a
    # classe: a mensagem pode trazer o caminho do arquivo ou um pedaço dele.
    Rails.logger.warn("[carteira][leitor] pdf_nao_abriu #{e.class}")
    raise Ilegivel, e.class.name
  end

  def indices
    return (0...@total).to_a if @seguintes && @total <= @maximo

    com_o_documento = do_documento
    return com_as_vizinhas(com_o_documento) if com_o_documento.any?

    com_o_nome = do_nome
    return @seguintes ? com_as_vizinhas(com_o_nome) : com_o_nome if com_o_nome.any?

    (0...@total).first(@seguintes ? @maximo : PRIMEIRAS)
  end

  # As páginas do documento entram todas (já são no máximo @maximo); o que sobra do teto vai para as vizinhas, na ordem.
  def com_as_vizinhas(chaves)
    vizinhas = @seguintes ? [*(chaves.first + 1)...@total, *(0...chaves.first).to_a.reverse] : chaves.flat_map { |indice| [indice - 1, indice + 1] }
    vizinhas = vizinhas.uniq.select { |indice| indice.between?(0, @total - 1) } - chaves
    (chaves + vizinhas.first(@maximo - chaves.size)).sort
  end

  def do_documento
    return [] unless Carteira::Leitor::Ancora::TAMANHOS_DE_DOCUMENTO.include?(@documento.length)

    onde { |texto| TOKENS.digitos(texto).include?(@documento) }
  end

  def do_nome
    return [] if @nome.length < MINIMO_DO_NOME

    onde { |texto| Carteira::Chave.seguradora(texto).include?(@nome) }
  end

  # Os índices das primeiras @maximo páginas, até TETO_DE_BUSCA, cujo texto passa na conferência.
  def onde
    (0...@total).first(TETO_DE_BUSCA).lazy.select { |indice| yield texto(indice) }.first(@maximo)
  end

  # O texto que o PDF traz na página.
  def texto(indice)
    @textos[indice] ||= em_utf8(do_leitor_de_pdf(indice))
  end

  # Página que o leitor de PDF não entende (qualquer erro dele) conta como sem texto, e o registro leva a classe do
  # erro e o número da página.
  def do_leitor_de_pdf(indice)
    @paginas[indice].text
  rescue StandardError => e
    Rails.logger.warn("[carteira][leitor] pagina_ilegivel pagina=#{indice + 1} #{e.class}")
    ''
  end

  # Sempre uma cópia: o leitor de PDF devolve um texto congelado na página vazia, e marcar a codificação mexe nele.
  def em_utf8(texto)
    texto.to_s.dup.force_encoding('UTF-8').scrub('')
  end

  def sem_texto?(texto)
    texto.strip.length < MINIMO_DE_TEXTO
  end

  def texto_ou_ocr(indice)
    do_pdf = texto(indice)
    return do_pdf unless @ocr && sem_texto?(do_pdf)

    ocr(indice) || do_pdf
  end

  # Falha de UMA página (o ImageMagick ou o tesseract a recusou, estourou o tempo, ou a máquina não tem o tesseract):
  # ela fica sem texto e as outras seguem.
  def ocr(indice)
    return unless cabe?(@paginas[indice])

    em_utf8(PROCESSADORES::Rasterizacao.pagina(@caminho, indice) { |png| PROCESSADORES::Ocr.ler(png) })
  rescue PROCESSADORES::Rasterizacao::Falhou, PROCESSADORES::Ocr::Falhou, PROCESSADORES::Ocr::Indisponivel => e
    Rails.logger.warn("[carteira][leitor] ocr_falhou pagina=#{indice + 1} #{e.class}")
    @ocr_falhou = true
    nil
  end

  # O mesmo teto de pixels do OCR da base: acima dele o ImageMagick, com os limites da Rasterizacao, não comporta.
  def cabe?(pagina)
    largura, altura = PROCESSADORES::TamanhoDaPagina.em_pontos(pagina)
    return false if largura.nil?

    por_ponto = PROCESSADORES::PdfOcr::DPI_POR_PONTO
    (largura * por_ponto) * (altura * por_ponto) <= PROCESSADORES::PdfOcr::MAX_PIXELS_PAGINA
  end
end
