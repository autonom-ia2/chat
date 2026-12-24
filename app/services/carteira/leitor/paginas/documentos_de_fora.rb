# As páginas que ninguém leu trazem o CPF ou o CNPJ de outra pessoa? (#4146) O agente manda o arquivo inteiro ao cliente, e só com
# esta conferência (Carteira::Coberturas::Ler). É parte de Carteira::Leitor::Paginas: usa as páginas e o OCR dela.
module Carteira::Leitor::Paginas::DocumentosDeFora
  TOKENS = Carteira::Leitor::Tokens
  # A imagem deste tamanho (em pixels) numa página com menos texto que isto pode ser uma folha escaneada com carimbo ou cabeçalho.
  PIXELS_DE_FOLHA = 1_000_000
  POUCO_TEXTO = 500
  # Quantas páginas a mais `sem_documento_de_fora?` lê no OCR, que é da máquina e não custa: são segundos por página.
  MAXIMO_A_CONFERIR = 12
  # Os comandos de desenho de uma página em branco. Uma linha de texto desenhada em curvas já passa disto.
  MAXIMO_DO_VERSO_EM_BRANCO = 200

  # Nenhuma página traz um CPF ou CNPJ, inteiro ou com dígitos escondidos, que não esteja nas que foram lidas (#4146). A folha
  # escaneada passa pelo OCR: a primeira chamada é com o arquivo ainda no lugar. Falso também quando não dá para saber: a folha que
  # o OCR não lê, ou páginas demais.
  def sem_documento_de_fora?
    return @sem_documento_de_fora if defined?(@sem_documento_de_fora)

    escolhidas
    @sem_documento_de_fora = @total <= Carteira::Leitor::Paginas::TETO_DE_BUSCA && so_documentos_das_escolhidas?
  end

  private

  def so_documentos_das_escolhidas?
    escaneadas = (0...@total).select { |indice| escaneada?(indice) }
    return false if (escaneadas - @ocrs.keys).size > MAXIMO_A_CONFERIR

    lidas = escaneadas.map { |indice| [indice, ocr(indice).to_s] }
    return false if lidas.any? { |_, lida| sem_texto?(lida) }

    de_fora(lidas + (0...@total).map { |indice| [indice, texto(indice)] }).empty?
  end

  # textos: [índice da página, texto]. O escondido só é procurado no que não foi lido, e o que se vê que é de um dos conhecidos é
  # dele mesmo: a seguradora costuma esconder o CPF do próprio segurado.
  def de_fora(textos)
    lido = escolhidas.map(&:texto)
    inteiros = documentos_em(lido)
    conhecidos = [@documento, *inteiros, *escondidos_em(lido)]
    escondidos = escondidos_em(textos.map { |indice, texto| sem_o_lido(indice, texto) })
    (documentos_em(textos.map(&:last)) - inteiros) +
      escondidos.reject { |escondido| conhecidos.any? { |conhecido| TOKENS.o_mesmo?(escondido, conhecido) } }
  end

  def sem_o_lido(indice, texto) = texto.delete_prefix(escolhidas.find { |pagina| pagina.numero == indice + 1 }&.texto.to_s)

  def escondidos_em(textos) = textos.flat_map { |texto| TOKENS.new(texto).documentos_escondidos }

  # Há algo nela que o texto do PDF não diz.
  def escaneada?(indice)
    do_pdf = texto(indice)
    return !em_branco?(indice) if sem_texto?(do_pdf)

    do_pdf.strip.length < POUCO_TEXTO && imagem_de_folha?(indice)
  end

  def imagem_de_folha?(indice)
    @paginas[indice].xobjects.values.any? do |desenho|
      desenho.hash[:Subtype] == :Image && desenho.hash[:Width].to_i * desenho.hash[:Height].to_i >= PIXELS_DE_FOLHA
    end
  rescue StandardError => e
    Rails.logger.warn("[carteira][leitor] pagina_ilegivel pagina=#{indice + 1} #{e.class}")
    true
  end

  # Sem texto, sem imagem e quase sem comando de desenho: o verso em branco.
  def em_branco?(indice)
    @paginas[indice].xobjects.empty? && @paginas[indice].raw_content.length < MAXIMO_DO_VERSO_EM_BRANCO
  rescue StandardError => e
    Rails.logger.warn("[carteira][leitor] pagina_ilegivel pagina=#{indice + 1} #{e.class}")
    false
  end

  def documentos_em(textos)
    numeros = textos.map { |texto| TOKENS.new(texto) }.flat_map { |tokens| tokens.numeros.compact + tokens.documentos_em_pedacos }
    numeros.select { |numero| Relacionamentos::NumeroDeDocumento.guardado(numero).valido? }
  end
end
