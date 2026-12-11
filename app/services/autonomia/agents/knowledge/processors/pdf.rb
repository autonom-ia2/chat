module Autonomia
  module Agents
    module Knowledge
      module Processors
        # pdf: extração de texto via gem `pdf-reader` (PDF::Reader). A gem é opcional neste fork —
        # se ausente, degrada p/ UnsupportedFormat (a fonte vira `failed` com mensagem clara) em vez
        # de quebrar o boot. Concatena o texto de cada página. Quando o PDF é escaneado (sem camada
        # de texto), a extração normal volta vazia; nesse caso cai p/ OCR (PdfOcr: Rasterizacao + Ocr).
        class Pdf < Base
          include PdfOcr
          include PdfParagrafos
          include PdfBlocos
          include PdfTabelas

          # Abaixo deste tamanho (após strip) a extração é "quase vazia" (PDF escaneado / só imagem):
          # vale tentar OCR em vez de marcar a fonte como falha por texto ausente.
          OCR_MIN_CHARS = 20
          # #1426 (revisão adversarial) — na Fase 2, teto de páginas da extração de TEXTO. Ler a camada de texto é barato
          # (milissegundos por página), mas sem teto um PDF de milhares de páginas vira uma base enorme de um material só.
          # O que passar fica de fora e o dono é avisado. Fora da Fase 2 e na Lia (agente protegido), sem teto, como antes.
          # #3540 — 300 → 1000 (decisão do Rodrigo, 11/12). Medido no M4 num PDF sintético de 1000 páginas densas, só a extração
          # base do pdf-reader (page.text e runs): 48 MB de memória e 113 s (a VPS leva 1,5 a 3 vezes isso, estimado), ~4,7
          # milhões de caracteres, ~3 mil trechos. Os parágrafos e os blocos por cima disso não foram medidos.
          MAX_PAGINAS_TEXTO = 1000
          # #3540 — a cada tantas páginas lidas, a extração anota "página X de N" no material (PdfOcr#anotar_progresso): o PDF
          # de 1000 páginas leva minutos, e sem progresso o painel o daria por parado depois de Source::TETO_DA_RELEITURA.
          PAGINAS_POR_PROGRESSO = 25
          # #1426 (t4e) — material grande: acima disto, na Fase 2 e fora da Lia, o texto também sai em seções de
          # PAGINAS_POR_SECAO páginas (Source#secoes), para cada trecho saber de que páginas veio e o resumo cobrir o
          # material inteiro, não só o começo. O material pequeno fica como antes.
          PAGINAS_DE_MATERIAL_GRANDE = 50
          PAGINAS_POR_SECAO = 25
          # #1431 (F1) — o PDF tem a flag dele; os outros formatos, Base::FLAG_DOS_FORMATOS (#3536).
          FLAG_DO_PDF = 'rag_corte_por_estrutura'.freeze

          # OCR é OPCIONAL porque o custo dele não tem teto: rasteriza página por página a 300 DPI e
          # passa cada uma pelo tesseract. Num PDF escaneado de poucos MB isso são dezenas de páginas
          # e centenas de segundos.
          #
          # Na INGESTÃO da base de conhecimento vale (default `true`): roda em job, ninguém espera, e
          # um manual escaneado sem OCR não vira conhecimento nenhum.
          #
          # No ATENDIMENTO não vale: o cliente está do outro lado e o turno tem teto de 120s. Lá o
          # chamador passa `ocr: false`, e um PDF sem camada de texto simplesmente não é lido — o
          # agente pede os dados, que é o comportamento que já existia antes de haver leitura de PDF.
          def initialize(source, ocr: true)
            super(source)
            @ocr = ocr
          end

          attr_reader :paginas_total

          def extract
            ensure_gem!
            @paginas_de_fora = {}
            texto = with_tempfile do |path|
              todas = PDF::Reader.new(path).pages
              @paginas_total = todas.size
              paginas = paginas_do_texto(todas)
              textos = textos_das_paginas(paginas)
              text = textos.join
              next ocr_fallback(text, path, paginas) if @ocr && text.strip.length < OCR_MIN_CHARS

              ocr = ocr_do_misto(path, paginas, textos)
              textos = com_textos_do_ocr(textos, ocr)
              registrar_secoes(textos)
              registrar_blocos(paginas, ocr)
              textos.join
            end
            registrar_paginas_de_fora
            texto
          rescue PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError => e
            raise ExtractionError, erro_do_leitor(e)
          end

          private

          # #3542 — PDF com senha (ou uma proteção que o leitor não abre; o EncryptedPDFError é filho do
          # UnsupportedFeatureError) não é arquivo estragado: a pessoa salva uma cópia sem senha. Sem a mensagem do leitor,
          # que repete a senha tentada.
          def erro_do_leitor(erro)
            erro.is_a?(PDF::Reader::EncryptedPDFError) ? 'pdf_protegido' : "pdf_parse_failed: #{erro.message}"
          end

          # #1426 (#2425) — no material da base de conhecimento, de qualquer conta, cada página sai em parágrafos pela posição
          # das linhas (PdfParagrafos): é conserto de defeito, não novidade da Fase 2. Fica com o `page.text` da main o que não é
          # material da base (anexo da conversa, leitor de mídia do CRM, Guia: objetos sem agente), a Lia (instrução mantida)
          # e o Guia (system_key).
          def textos_das_paginas(paginas)
            textos = agente_da_base? ? textos_em_paragrafos(paginas) : paginas.map { |page| "#{page.text}\n" }
            textos.map { |texto| texto.force_encoding('UTF-8').scrub('') }
          end

          # #3540 — as linhas de cada página saem uma vez por leitura: o texto (PdfParagrafos) e os blocos (PdfBlocos) leem as
          # mesmas, e o PDF grande não é lido duas vezes. Cada PAGINAS_POR_PROGRESSO páginas novas, o progresso.
          def linhas_da_pagina(page)
            @linhas_por_pagina ||= {}.compare_by_identity
            @linhas_por_pagina.fetch(page) do
              lidas = @linhas_por_pagina.size
              anotar_progresso(lidas + 1, @paginas_a_ler) if @paginas_a_ler && (lidas % PAGINAS_POR_PROGRESSO).zero?
              @linhas_por_pagina[page] = super
            end
          end

          def fase2_na_conta?
            @source.respond_to?(:account) && Autonomia::Agents::Fase2.ligada?(@source.account)
          end

          # A Lia (instrução mantida pela Autonom.ia) fica como na main, também na Fase 2.
          def agente_protegido?
            @source.respond_to?(:agent) && @source.agent&.instrucao_mantida? == true
          end

          # #3540 — o progresso da extração (linhas_da_pagina) conta as páginas a ler, como o do OCR: só onde há teto.
          def paginas_do_texto(pages)
            com_teto = fase2_na_conta? && !agente_protegido?
            @paginas_a_ler = [pages.size, MAX_PAGINAS_TEXTO].min if com_teto
            return pages unless com_teto && pages.size > MAX_PAGINAS_TEXTO

            alem = pages.size - MAX_PAGINAS_TEXTO
            @paginas_de_fora = @paginas_de_fora.merge('texto_teto' => MAX_PAGINAS_TEXTO, 'texto_alem_do_teto' => alem)
            pages.first(MAX_PAGINAS_TEXTO)
          end

          # As seções do material grande, pelo texto de cada página lida (em ordem, a partir da 1ª).
          def registrar_secoes(textos)
            return unless textos.size > PAGINAS_DE_MATERIAL_GRANDE && fase2_na_conta? && !agente_protegido?
            return unless @source.respond_to?(:secoes=)

            @source.secoes = textos.each_slice(PAGINAS_POR_SECAO).with_index.map do |grupo, indice|
              inicio = (indice * PAGINAS_POR_SECAO) + 1
              { 'paginas' => [inicio, inicio + grupo.size - 1], 'texto' => grupo.join }
            end
          end

          # #1431 (F1) — com a flag rag_corte_por_estrutura, os blocos do PDF (PdfBlocos) para o corte por seção, pela porta
          # comum (Base#entregar_blocos: o material da base que já sai em parágrafos; a Lia fica como está). PDF escaneado
          # (OCR) entrega os blocos no PdfOcr (#3535); a página de imagem do PDF misto, lida pelo OCR, entra aqui no lugar dela.
          def registrar_blocos(paginas, ocr)
            entregar_blocos(flag: FLAG_DO_PDF) { blocos_em_paragrafos(paginas, ocr) }
          end

          # #3535 — o texto da página de imagem do PDF misto, lida pelo OCR, no lugar do texto vazio dela.
          def com_textos_do_ocr(textos, ocr)
            ocr.reduce(textos) do |lidos, (indice, lida)|
              texto = textos_das_linhas([lida[:linhas]], [lida[:folha]]) { '' }.first
              lidos.dup.tap { |novos| novos[indice] = texto }
            end
          end

          # O que ficou de fora desta leitura vai para o log e para o material (Source#paginas_de_fora, gravado pelo
          # mark_ready! sob a guarda de token), para o aviso ao dono.
          def registrar_paginas_de_fora
            return if @paginas_de_fora.empty?

            # #1426 (4b) — o total de páginas do arquivo, para o aviso dizer "li X das N". Só na Fase 2, fora da Lia: fora
            # dela, o registro é o da main.
            @paginas_de_fora = @paginas_de_fora.merge('paginas_total' => @paginas_total) if paginas_total?
            Rails.logger.warn("[autonomia] pdf_paginas_de_fora #{@paginas_de_fora.to_json}")
            @source.paginas_de_fora = @paginas_de_fora if @source.respond_to?(:paginas_de_fora=)
          end

          def paginas_total?
            @paginas_total.present? && fase2_na_conta? && !agente_protegido?
          end

          def ensure_gem!
            require 'pdf-reader'
          rescue LoadError
            raise UnsupportedFormat, 'pdf_support_unavailable'
          end
        end
      end
    end
  end
end
