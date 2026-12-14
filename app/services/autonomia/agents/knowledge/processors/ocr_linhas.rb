# #3535 — a página lida pelo OCR nas mesmas linhas do PDF digitado (PdfParagrafos#linhas_da_pagina), para o PDF escaneado,
# a página de imagem do PDF misto e a foto passarem pelas mesmas regras de título, parágrafo, item e tabela (PdfBlocos,
# PdfTabelas) e irem ao corte por seção.
#
# Vem do hOCR do tesseract (Ocr.ler_hocr): cada palavra com a caixa dela, e cada linha do tesseract com a linha de base e a
# altura da letra (x_size). Só posição, nada do texto:
# - a palavra fica na altura da linha de base da linha dela, levada até a borda esquerda da folha: na folha escaneada torta,
#   todas as linhas têm a mesma inclinação, e assim a distância entre elas fica a de verdade (medir cada palavra no ponto
#   dela misturava as palavras de duas linhas vizinhas a partir de ~1,5°) e as colunas da mesma fileira ficam na mesma
#   altura;
# - as linhas são remontadas como no PDF: palavras na mesma altura (diferença até MESMA_LINHA da letra), da esquerda para a
#   direita. Assim a fileira de uma tabela vira uma linha só, mesmo quando o tesseract leu cada coluna como um bloco
#   separado, e cada palavra é um trecho com a posição dele (a coluna, para o PdfTabelas);
# - tudo em pontos, como o PDF: pixels divididos por `por_ponto` (300 DPI / 72 na página rasterizada). No PDF misto, as
#   páginas lidas pelo OCR e as de texto ficam na mesma medida;
# - o OCR não conhece a fonte: toda linha leva FONTE_DO_OCR, e as regras de fonte do PDF (negrito curto, cabeçalho em
#   negrito) não disparam. No PDF misto, a linha do OCR leva a fonte do corpo das páginas de texto (`com_fonte`), para não
#   parecer um título fora da fonte do corpo;
# - sem fonte, o título do mesmo tamanho do texto ("CLÁUSULA 2 - DA MATRÍCULA", em negrito no original) só se vê pelo
#   espaço: a linha curta com espaço maior que ISOLADA espaços normais em cima e embaixo fica `isolada` (`com_isoladas`), e
#   o PdfParagrafos e o PdfBlocos a leem como título. A primeira e a última linha da página não contam (o rodapé
#   "Página 2 de 4" tem espaço grande só em cima), e o título tem texto de mais de uma linha logo embaixo: no cardápio com
#   uma linha em branco entre os itens, cada item é curto e espaçado, e nenhum é título;
# - o risco do tesseract (a borda da folha, a dobra) vira "|", "-" ou "." soltos de confiança baixa: a palavra sem letra
#   nem algarismo abaixo de CONFIANCA_DO_RUIDO sai. Palavra com letra fica, mesmo de confiança baixa: "escrito." com
#   confiança 9 ainda é a palavra certa.
module Autonomia::Agents::Knowledge::Processors::OcrLinhas
  FONTE_DO_OCR = 'ocr'.freeze
  # As classes de linha do hOCR do tesseract (texto corrido, título, legenda, texto solto).
  LINHAS = '.ocr_line, .ocr_header, .ocr_caption, .ocr_textfloat'.freeze
  # A altura da letra que o tesseract estima varia de linha para linha no mesmo corpo de texto: de 46 a 53 px na página A4
  # do escaneado da régua, a 300 DPI (15%). Até RUIDO_DA_LETRA de diferença da letra do corpo, a linha fica com a letra do
  # corpo; sem isso, cada linha de corpo seria "outro tamanho de letra" e o parágrafo se partiria linha a linha. O título
  # de verdade passa disso (64 px na mesma página, 33% acima).
  RUIDO_DA_LETRA = 0.2
  # Na página A4 do escaneado da régua: 19 pt entre as linhas do parágrafo, 21 entre os itens, 26 a 29 em volta do título.
  ISOLADA = 1.25
  # A linha só de maiúsculas tem a letra estimada até ~30% acima do corpo ("CLÁUSULA 4" com 15,8 pt num corpo de 12,5). A
  # linha isolada até LETRA_DAS_MAIUSCULAS acima fica com a letra do corpo; acima disso é título maior e mantém a letra.
  LETRA_DAS_MAIUSCULAS = 0.4
  CONFIANCA_DO_RUIDO = 50

  module_function

  # { linhas: [{ y:, direita:, letra:, fonte:, fonte_principal:, texto:, trechos: [{ x:, fim:, texto: }], ocr: true }],
  #   folha: [0, altura] }, de cima para baixo. Página sem palavra: linhas vazias e folha nil. A saída do tesseract chega em
  # bytes (Ocr lê o pipe em binário).
  def da_pagina(hocr, por_ponto:)
    documento = Nokogiri::HTML(hocr.to_s.dup.force_encoding(Encoding::UTF_8).scrub(''))
    altura = caixa(documento.at_css('.ocr_page'))&.last.to_f
    palavras = documento.css('.ocrx_word').filter_map { |palavra| palavra_lida(palavra, altura, por_ponto) }
    linhas = linhas(palavras)
    { linhas: linhas, folha: linhas.empty? ? nil : [0, altura / por_ponto] }
  end

  # As linhas de todas as páginas lidas do documento, prontas para o PdfParagrafos e o PdfBlocos: a letra do corpo no lugar
  # do ruído e o título sem fonte marcado.
  def do_documento(linhas_por_pagina)
    corpo = letra_do_corpo(linhas_por_pagina.flatten)
    return linhas_por_pagina if corpo.nil?

    com_isoladas(com_letra_do_corpo(linhas_por_pagina, corpo), corpo)
  end

  # As linhas das páginas com a letra do corpo no lugar da que difere dela só pelo ruído do OCR.
  def com_letra_do_corpo(linhas_por_pagina, corpo)
    linhas_por_pagina.map do |linhas|
      linhas.map { |linha| (linha[:letra] - corpo).abs <= corpo * RUIDO_DA_LETRA ? linha.merge(letra: corpo) : linha }
    end
  end

  # As linhas curtas com espaço grande em cima e embaixo, marcadas `isolada` (o título do mesmo tamanho do texto). O espaço
  # de linha é o quartil de baixo dos espaços das linhas do OCR de todas as páginas: o espaço entre itens (21 pt na régua)
  # é quase tão comum quanto o de linha (19 pt), e a mediana caía nele. A linha isolada fica com a letra do corpo: na linha
  # só de maiúsculas a altura que o tesseract estima varia muito ("CLÁUSULA 2" com 12,6 pt e "CLÁUSULA 4" com 15,8, no
  # mesmo negrito), e os títulos do mesmo nível ficariam em níveis diferentes. O título de letra bem maior (acima de
  # LETRA_DAS_MAIUSCULAS) e o que não está isolado (o nome no alto da primeira página) mantêm a letra e ficam acima deles.
  def com_isoladas(linhas_por_pagina, corpo)
    espacos = linhas_por_pagina.flat_map { |linhas| linhas.each_cons(2).map { |de_cima, de_baixo| de_cima[:y] - de_baixo[:y] } }
                               .select(&:positive?).sort
    return linhas_por_pagina if espacos.empty?

    normal = espacos[(espacos.size - 1) / 4]
    linhas_por_pagina.map { |linhas| marcar_isoladas(linhas, normal, corpo) }
  end

  def marcar_isoladas(linhas, normal, corpo)
    margem = linhas.pluck(:direita).max
    linhas.each_with_index.map do |linha, indice|
      cima = linhas[indice - 1] if indice.positive?
      next linha unless isolada?(linha, cima, linhas[indice + 1, 2], normal, margem)

      linha.merge(isolada: true, letra: linha[:letra] <= corpo * (1 + LETRA_DAS_MAIUSCULAS) ? corpo : linha[:letra])
    end
  end

  # Curta (para antes da margem por mais de duas letras), com linha em cima e embaixo, as duas longe, e texto de mais de
  # uma linha embaixo (as duas linhas de baixo no espaço normal).
  def isolada?(linha, cima, (baixo, depois), normal, margem)
    return false if cima.nil? || depois.nil? || linha[:direita] >= margem - (linha[:letra] * 2)

    cima[:y] - linha[:y] > normal * ISOLADA && linha[:y] - baixo[:y] > normal * ISOLADA && baixo[:y] - depois[:y] <= normal * ISOLADA
  end

  # As páginas do PDF misto lidas pelo OCR, na fonte e na letra do corpo das páginas de texto: a letra do corpo do OCR vira a
  # do PDF, e as outras na mesma proporção. Sem isso, o corpo do escaneado (a estimativa do OCR, 11 pt) seria "letra maior"
  # que o do digitado (10 pt), e cada parágrafo curto dele, um título.
  def no_corpo_do_pdf(linhas_por_pagina, fonte:, letra:)
    do_ocr = letra_do_corpo(linhas_por_pagina.flatten)
    fator = letra.to_f.positive? && do_ocr.to_f.positive? ? letra.to_f / do_ocr : 1
    linhas_por_pagina.map do |linhas|
      com_fonte(linhas, fonte).map { |linha| linha[:ocr] ? linha.merge(letra: linha[:letra] * fator) : linha }
    end
  end

  # As linhas do OCR com a fonte dada (a do corpo das páginas de texto, no PDF misto).
  def com_fonte(linhas, fonte)
    return linhas if fonte.nil?

    linhas.map { |linha| linha[:ocr] ? linha.merge(fonte: Set[fonte], fonte_principal: fonte) : linha }
  end

  # A letra que cobre mais texto, como a do corpo do PDF (PdfBlocos#letra_do_corpo), arredondada ao ponto inteiro: a
  # estimativa do OCR varia em fração de ponto de linha para linha.
  def letra_do_corpo(linhas)
    linhas.each_with_object(Hash.new(0)) { |linha, soma| soma[linha[:letra].round] += linha[:texto].length }.max_by(&:last)&.first
  end

  def palavra_lida(palavra, altura, por_ponto)
    texto = palavra.text.strip
    linha = palavra.ancestors(LINHAS).first
    return if texto.empty? || linha.nil? || caixa(palavra).nil? || caixa(linha).nil? || ruido?(palavra, texto)

    x0, _, x1 = caixa(palavra)
    { x: x0 / por_ponto, fim: x1 / por_ponto, y: (altura - base(linha, 0)) / por_ponto, letra: letra(linha) / por_ponto,
      texto: texto }
  end

  def ruido?(palavra, texto)
    atributos(palavra).fetch('x_wconf', ['100']).first.to_i < CONFIANCA_DO_RUIDO &&
      texto.each_char.none? { |caractere| caractere.upcase != caractere.downcase || caractere.between?('0', '9') }
  end

  # A altura da linha de base no ponto x (0: a borda esquerda da folha), em pixels de cima para baixo. No hOCR, "baseline
  # inclinação deslocamento" é a reta a partir do canto de baixo à esquerda da caixa da linha.
  def base(linha, posicao)
    x0, _, _, y1 = caixa(linha)
    inclinacao, deslocamento = atributos(linha).fetch('baseline', [0, 0]).map(&:to_f)
    y1 + deslocamento + (inclinacao * (posicao - x0))
  end

  # A altura da letra da linha (x_size); sem ela, a altura da caixa.
  def letra(linha)
    tamanho = atributos(linha)['x_size']&.first.to_f
    return tamanho if tamanho.positive?

    _, y0, _, y1 = caixa(linha)
    y1 - y0
  end

  def linhas(palavras)
    mesma = Autonomia::Agents::Knowledge::Processors::PdfParagrafos::MESMA_LINHA
    palavras.sort_by { |palavra| [-palavra[:y], palavra[:x]] }
            .slice_when { |anterior, palavra| (anterior[:y] - palavra[:y]).abs > palavra[:letra] * mesma }
            .map { |grupo| linha_das_palavras(grupo.sort_by { |palavra| palavra[:x] }) }
  end

  def linha_das_palavras(palavras)
    { y: palavras.first[:y], direita: palavras.pluck(:fim).max, letra: mediana(palavras.pluck(:letra)),
      fonte: Set[FONTE_DO_OCR], fonte_principal: FONTE_DO_OCR, texto: palavras.pluck(:texto).join(' '),
      trechos: palavras.map { |palavra| palavra.slice(:x, :fim, :texto) }, ocr: true }
  end

  def mediana(valores)
    valores.sort[(valores.size - 1) / 2]
  end

  # [x0, y0, x1, y1] da caixa, em pixels; nil sem caixa.
  def caixa(elemento)
    atributos(elemento)['bbox']&.map(&:to_i) if elemento
  end

  # O `title` do hOCR em pares: "bbox 1 2 3 4; x_size 46" => { 'bbox' => %w[1 2 3 4], 'x_size' => ['46'] }.
  def atributos(elemento)
    elemento['title'].to_s.split(';').to_h do |parte|
      chave, *valores = parte.split
      [chave, valores]
    end
  end
end
