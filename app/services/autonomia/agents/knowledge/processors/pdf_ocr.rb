# O OCR do PDF escaneado (incluído em Processors::Pdf): cada página vira PNG (Rasterizacao: ImageMagick com limite de
# recurso e tempo máximo) e passa pelo tesseract (Ocr, também com tempo máximo). Deps de sistema na imagem prod
# (docker/Dockerfile: imagemagick ghostscript tesseract-ocr tesseract-ocr-data-por poppler-utils).
#
# #1426 (revisão adversarial) — antes, cada página era aberta pelo nome "arquivo.pdf[N]", que não existe em disco: o OCR
# do PDF escaneado falhava sempre, em silêncio. Agora funciona, e por isso só roda na Fase 2 (piloto) e nunca na Lia;
# fora disso o resultado é o de antes: o texto original e o aviso no log (`fora_da_fase2` ou `agente_protegido`).
#
# Ficam de fora, e vão para o aviso ao dono (`ocr_*` em paginas_de_fora): as páginas depois de MAX_PAGINAS_OCR, a que a
# 300 DPI passaria do teto de pixels ou não tem tamanho legível (`ocr_grandes`), as que não couberam no prazo total
# (`ocr_prazo`) e as que o ImageMagick ou o tesseract recusaram (`ocr_falhou`). Antes de cada página, confere que esta
# leitura ainda é a vigente: se outra venceu, para sem gravar nada (Ingestor::Superseded, o no-op do ProcessJob).
#
# #3535 — o tesseract devolve a posição (hOCR, Ocr.ler_hocr) e a página vira as mesmas linhas do PDF digitado (OcrLinhas):
# o texto sai em parágrafos e os blocos (título pela altura da letra, parágrafo, item, tabela pela coluna) vão ao corte por
# seção, atrás da mesma flag do PDF. No PDF misto, a página sem texto que traz imagem é lida pelo OCR e entra na ordem das
# páginas (`ocr_do_misto`), com os mesmos tetos, prazo e aviso das páginas de fora.
module Autonomia::Agents::Knowledge::Processors::PdfOcr
  # Pixels por ponto da página no OCR: o PDF mede em pontos (72 por polegada) e a página é lida a 300 DPI.
  DPI_POR_PONTO = Autonomia::Agents::Knowledge::Processors::Rasterizacao::DPI / 72.0
  # Teto de páginas no OCR. Medido em 19/10 na base da imagem (Alpine 3.21, ImageMagick 7.1.1, tesseract 5.5): uma
  # página A4 leva ~0,8 s para rasterizar a 300 DPI e 0,4 a 0,8 s de OCR (1,2 a 1,6 s por página). #3540 — 30 → 100
  # (decisão do Rodrigo, 11/12): ~2 a 2,7 min de job. A memória não muda: uma página por vez, com os limites da Rasterizacao.
  MAX_PAGINAS_OCR = 100
  # Prazo total do OCR de um PDF: #3540 — 15 min, de 3 a 4 vezes o esperado para 100 páginas (era 5 min para 30). Cada
  # página recebe o menor entre o seu tempo máximo e o que resta do prazo, então a soma nunca passa dele. O progresso de
  # cada página renova o material: ele não passa por parado (Source::TETO_DA_RELEITURA) enquanto lê.
  PRAZO_OCR = 900
  # Teto de pixels de uma página a 300 DPI. Menor que o da foto (40 MP) porque o ImageMagick, com os limites da
  # Rasterizacao, não comporta mais: medido em 19/10 na imagem (Alpine 3.21, ImageMagick 7.1.1-41 Q16-HDRI), 24,3 MP
  # (1000 × 1400 pt) rasteriza e 27,3 MP (1050 × 1500 pt) falha por falta de cache. A3 tem 17,4 MP; A2 (34,8 MP) fica de
  # fora.
  MAX_PIXELS_PAGINA = 24_000_000
  # Falhas de UMA página (o ImageMagick ou o tesseract a recusou, ou estourou o tempo): ela é pulada e as outras seguem.
  FALHAS_DA_PAGINA = [Autonomia::Agents::Knowledge::Processors::Rasterizacao::Falhou,
                      Autonomia::Agents::Knowledge::Processors::Ocr::Falhou].freeze

  # O relógio do prazo (monotônico), à parte para o spec controlar o tempo.
  def self.agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  private

  # Por que o OCR não roda neste material: fora do piloto, ou agente protegido (a Lia, de instrução mantida). nil = roda.
  def motivo_sem_ocr
    return 'fora_da_fase2' unless fase2_na_conta?

    'agente_protegido' if agente_protegido?
  end

  # Só as falhas esperadas (binário ausente ou que recusou, tempo estourado, PDF que o leitor não entende) voltam ao
  # texto original com aviso no log. Outra leitura que venceu sobe como está (no-op do job). Qualquer outra falha vai ao
  # Sentry e sobe: é bug, não PDF ruim.
  def ocr_fallback(text, path, pages)
    motivo = motivo_sem_ocr
    if motivo
      Rails.logger.warn("[autonomia] pdf_ocr_unavailable: #{motivo}")
      return text
    end

    linhas, folhas = linhas_do_ocr(ocr_pages(path, pages))
    ocr = textos_das_linhas(linhas, folhas) { '' }.join.force_encoding('UTF-8').scrub('').strip
    return text if ocr.length < Autonomia::Agents::Knowledge::Processors::Pdf::OCR_MIN_CHARS

    marcar_leitura_de_imagem
    entregar_blocos(flag: Autonomia::Agents::Knowledge::Processors::Pdf::FLAG_DO_PDF) { blocos_das_linhas(linhas, folhas) }
    ocr
  rescue Autonomia::Agents::Knowledge::Ingestor::Superseded
    raise
  rescue StandardError => e
    raise_inesperada!(e) unless falha_esperada?(e)
    Rails.logger.warn("[autonomia] pdf_ocr_unavailable: #{e.class}: #{e.message}")
    text
  end

  # #3535 — PDF misto: as páginas sem texto que trazem imagem (o documento escaneado no meio do digitado) são lidas pelo OCR.
  # { índice => { linhas:, folha: } } das que deram texto; {} fora da Fase 2, na Lia, sem OCR (`ocr: false`) e quando o
  # OCR falha (a leitura fica com as páginas de texto, como antes, e o log diz por quê).
  def ocr_do_misto(path, pages, textos)
    imagens = @ocr ? paginas_de_imagem(pages, textos) : []
    return {} if imagens.empty? || !motivo_sem_ocr.nil?

    lidas = ocr_das_imagens(path, imagens)
    marcar_leitura_de_imagem if lidas.any?
    lidas
  rescue Autonomia::Agents::Knowledge::Ingestor::Superseded
    raise
  rescue StandardError => e
    # O erro inesperado vai ao Sentry, mas não derruba a leitura: as páginas de texto já foram lidas, e o PDF que era lido
    # antes do OCR do misto continua sendo (no escaneado, sem o OCR não sobra texto, e por isso lá ele sobe).
    ChatwootExceptionTracker.new(e, account: @source.account).capture_exception unless falha_esperada?(e)
    Rails.logger.warn("[autonomia] pdf_ocr_misto_unavailable: #{e.class}: #{e.message}")
    {}
  end

  def ocr_das_imagens(path, imagens)
    candidatas = imagens.first(MAX_PAGINAS_OCR)
    cabem, grandes = candidatas.partition { |page, _| pagina_cabe?(page) }
    leitura = ler_no_prazo(path, cabem, total: @paginas_total)
    anotar_ocr(alem: imagens.size - candidatas.size, grandes: numeros(grandes), prazo: leitura[:prazo], falhou: leitura[:falhou])
    paginas_lidas(leitura[:lidas])
  rescue Autonomia::Agents::Knowledge::Ingestor::Superseded
    raise
  rescue StandardError
    # Sem o tesseract, ou com um bug no meio, nenhuma página de imagem entra: o dono fica sabendo quais ficaram de fora.
    anotar_ocr(alem: imagens.size - candidatas.size, grandes: [], prazo: [], falhou: numeros(candidatas))
    raise
  end

  # { índice => { linhas:, folha: } } das páginas lidas que deram alguma linha.
  def paginas_lidas(lidas)
    linhas, folhas = linhas_do_ocr(lidas.values)
    lidas.keys.each_with_index.to_h { |indice, posicao| [indice, { linhas: linhas[posicao], folha: folhas[posicao] }] }
         .reject { |_, lida| lida[:linhas].empty? }
  end

  # [página, índice] das páginas sem texto que trazem imagem.
  def paginas_de_imagem(pages, textos)
    pages.each_with_index.select { |page, indice| textos[indice].strip.empty? && imagem?(page) }
  end

  # A página tem imagem ou desenho próprio (XObject): a folha em branco, sem nada, não vai ao OCR.
  def imagem?(page)
    page.xobjects.any?
  rescue PDF::Reader::MalformedPDFError
    false
  end

  # As linhas de cada página lida (com a letra do corpo no lugar da que só difere pelo ruído do OCR) e a folha dela. A
  # página que não deu leitura fica sem linha, no lugar dela.
  def linhas_do_ocr(paginas)
    linhas = Autonomia::Agents::Knowledge::Processors::OcrLinhas.do_documento(paginas.map { |pagina| pagina ? pagina[:linhas] : [] })
    [linhas, paginas.map { |pagina| pagina&.dig(:folha) }]
  end

  def marcar_leitura_de_imagem
    @source.leitura_de_imagem = true if @source.respond_to?(:leitura_de_imagem=)
  end

  def falha_esperada?(erro)
    [*FALHAS_DA_PAGINA, Autonomia::Agents::Knowledge::Processors::Ocr::Indisponivel,
     PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError].any? { |classe| erro.is_a?(classe) }
  end

  def raise_inesperada!(erro)
    ChatwootExceptionTracker.new(erro, account: @source.account).capture_exception
    raise erro
  end

  # Se todas as páginas tentadas falharem, o que ficou de fora é anotado e a última falha sobe: o resultado é o de
  # antes (texto original e o aviso), agora com o aviso ao dono.
  def ocr_pages(pdf_path, pages)
    candidatas = pages.first(MAX_PAGINAS_OCR).each_with_index.to_a
    cabem, grandes = candidatas.partition { |page, _| pagina_cabe?(page) }
    leitura = ler_no_prazo(pdf_path, cabem)
    anotar_ocr(alem: pages.size - candidatas.size, grandes: numeros(grandes), prazo: leitura[:prazo], falhou: leitura[:falhou])
    raise leitura[:erro] if leitura[:lidas].empty? && leitura[:erro]

    # #3535 — uma posição por página tentada, na ordem: a que não deu leitura fica nil e a numeração das outras não muda.
    Array.new(candidatas.size) { |indice| leitura[:lidas][indice] }
  end

  # Lê as páginas em ordem enquanto houver prazo; as que sobrarem vão para `prazo`. #1427: antes de cada uma, anota no material
  # "página X de N" (N = as que vão ser lidas, até MAX_PAGINAS_OCR), que a linha do material mostra enquanto lê. No PDF misto
  # (`total`), X é o número da página no PDF e N o total dele: lê só as páginas de imagem, no meio das outras.
  def ler_no_prazo(pdf_path, paginas, total: nil)
    limite = Autonomia::Agents::Knowledge::Processors::PdfOcr.agora + PRAZO_OCR
    leitura = { lidas: {}, prazo: [], falhou: [], erro: nil }
    paginas.each_with_index do |(_, index), posicao|
      return leitura.merge(prazo: numeros(paginas.drop(posicao))) unless restante(limite).positive?

      conferir_leitura_vigente!
      total ? anotar_progresso(index + 1, total) : anotar_progresso(posicao + 1, paginas.size)
      leitura = ler_pagina(pdf_path, index, limite, leitura)
    end
    leitura
  end

  # Uma página que o ImageMagick ou o tesseract recusa é pulada e anotada em `falhou` (em `prazo`, se o prazo acabou no
  # meio dela); as outras seguem. Sem o tesseract (Ocr::Indisponivel) nenhuma página vai funcionar: sobe e para tudo.
  def ler_pagina(pdf_path, index, limite, leitura)
    processadores = Autonomia::Agents::Knowledge::Processors
    tempo = [processadores::Rasterizacao::TEMPO_MAXIMO, restante(limite)].min
    pagina = processadores::Rasterizacao.pagina(pdf_path, index, tempo: tempo) do |png|
      hocr = processadores::Ocr.ler_hocr(png, tempo: restante(limite).clamp(0.1, processadores::Ocr::TEMPO_MAXIMO))
      processadores::OcrLinhas.da_pagina(hocr, por_ponto: DPI_POR_PONTO)
    end
    leitura.merge(lidas: leitura[:lidas].merge(index => pagina))
  rescue *FALHAS_DA_PAGINA => e
    Rails.logger.warn("[autonomia] pdf_ocr_pagina_falhou pagina=#{index + 1} #{e.class}: #{e.message}")
    motivo = restante(limite).positive? ? :falhou : :prazo
    leitura.merge(motivo => leitura[motivo] + [index + 1]).merge(erro: e)
  end

  def restante(limite)
    limite - Autonomia::Agents::Knowledge::Processors::PdfOcr.agora
  end

  def conferir_leitura_vigente!
    return unless @source.respond_to?(:leitura_vigente?)
    raise Autonomia::Agents::Knowledge::Ingestor::Superseded, 'leitura_superada' unless @source.leitura_vigente?
  end

  def anotar_progresso(pagina, total)
    @source.anotar_progresso!(pagina: pagina, total: total) if @source.respond_to?(:anotar_progresso!)
  end

  def numeros(paginas)
    paginas.map { |_, index| index + 1 }
  end

  def pagina_cabe?(page)
    largura, altura = Autonomia::Agents::Knowledge::Processors::TamanhoDaPagina.em_pontos(page)
    return false if largura.nil?

    (largura * DPI_POR_PONTO) * (altura * DPI_POR_PONTO) <= MAX_PIXELS_PAGINA
  end

  def anotar_ocr(alem:, grandes:, prazo:, falhou:)
    return if alem.zero? && [grandes, prazo, falhou].all?(&:empty?)

    @paginas_de_fora = @paginas_de_fora.merge(
      'ocr_teto' => MAX_PAGINAS_OCR, 'ocr_alem_do_teto' => alem, 'ocr_grandes' => grandes, 'ocr_prazo' => prazo,
      'ocr_falhou' => falhou
    )
  end
end
