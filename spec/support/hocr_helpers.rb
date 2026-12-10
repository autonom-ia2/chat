# #3535 — hOCR sintético, no formato que o tesseract devolve (`tesseract imagem stdout hocr`), para os specs do OCR com
# posição sem o binário: a página (`ocr_page` com a caixa da folha), as linhas (`ocr_line` com caixa, linha de base e
# altura da letra) e as palavras (`ocrx_word` com caixa e confiança). Medidas em pixels, como a página A4 a 300 DPI.
module HocrHelpers
  A4_A_300_DPI = [2480, 3508].freeze

  # `linhas`: [{ base:, letra:, palavras: [[x, texto], [x, texto, confiança]], inclinacao: 0 }], `base` em pixels a partir
  # do alto da folha. A caixa de cada palavra vai de x até o fim do texto, na proporção da letra.
  def hocr_pagina(linhas, folha: A4_A_300_DPI)
    corpo = linhas.each_with_index.map { |linha, indice| hocr_linha(linha, indice) }.join("\n")
    <<~HOCR
      <?xml version="1.0" encoding="UTF-8"?>
      <html xmlns="http://www.w3.org/1999/xhtml"><head><meta name="ocr-system" content="tesseract 5.5.0" /></head><body>
      <div class="ocr_page" id="page_1" title="image &quot;pagina.png&quot;; bbox 0 0 #{folha.join(' ')}; ppageno 0">
      <div class="ocr_carea"><p class="ocr_par">
      #{corpo}
      </p></div></div></body></html>
    HOCR
  end

  # Texto em linhas de cima para baixo, com a margem e o espaço de linha do corpo; linha em branco é espaço de parágrafo.
  def hocr_de(texto, letra: 46, entrelinha: 80, margem: 300)
    base = 300
    linhas = texto.split("\n").each_with_object([]) do |linha, lidas|
      base += linha.strip.empty? ? entrelinha / 2 : entrelinha
      lidas << { base: base, letra: letra, palavras: palavras_em_fila(linha, margem, letra) } unless linha.strip.empty?
    end
    hocr_pagina(linhas)
  end

  def palavras_em_fila(linha, margem, letra)
    x = margem
    linha.split.map do |palavra|
      [x, palavra].tap { x += largura_da_palavra(palavra, letra) + (letra * 0.5) }
    end
  end

  def largura_da_palavra(palavra, letra)
    (palavra.length * letra * 0.6).round
  end

  def hocr_linha(linha, indice)
    letra = linha[:letra]
    palavras = linha[:palavras].each_with_index.map do |(x, texto, confianca), posicao|
      %(<span class="ocrx_word" id="word_#{indice}_#{posicao}" title="#{caixa_hocr(x, texto, linha)}; ) +
        %(x_wconf #{confianca || 95}">#{CGI.escapeHTML(texto)}</span>)
    end
    inicio, = linha[:palavras].first
    x_fim, texto_fim = linha[:palavras].last
    caixa = "bbox #{inicio} #{linha[:base] - letra} #{x_fim + largura_da_palavra(texto_fim, letra)} #{linha[:base]}"
    %(<span class="ocr_line" id="line_#{indice}" title="#{caixa}; baseline #{linha[:inclinacao] || 0} 0; x_size #{letra}; ) +
      %(x_descenders 10; x_ascenders 12">#{palavras.join(' ')}</span>)
  end

  def caixa_hocr(inicio, texto, linha)
    "bbox #{inicio} #{linha[:base] - linha[:letra]} #{inicio + largura_da_palavra(texto, linha[:letra])} #{linha[:base]}"
  end
end

RSpec.configure { |config| config.include HocrHelpers }
