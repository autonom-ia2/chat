module Autonomia
  module Agents
    module Knowledge
      module Processors
        # xlsx: leitura de planilha via gem `roo` -> linhas em texto CSV-like (uma linha por linha
        # da planilha, células separadas por " | "). A gem é opcional neste fork — se ausente,
        # degrada p/ UnsupportedFormat (fonte vira `failed`), sem bloquear o release.
        # #1431 (PR 2b #3536) — com a flag rag_corte_formatos, os blocos pela posição das células (PlanilhaBlocos), com o
        # valor como a planilha o guarda, sem o ruído do ponto flutuante; o texto devolvido é o de antes.
        class Xlsx < Base
          include PlanilhaBlocos

          # #3541 — teto do XML descomprimido (anti zip-bomb), o mesmo do Word e do PowerPoint: a planilha que chega por link
          # (ou pela tela) não abre no Roo se, expandida, passar disto. O rubyzip confere o tamanho declarado ao extrair.
          # #3540 — conta o que o Roo lê (o XML e as relações), não as fotos: a planilha com foto grande não é mais "grande
          # demais". O Roo ainda grava as fotos (`media/image*`) no disco ao abrir, e o que ele grava inteiro tem um teto
          # próprio (MAX_EXTRAIDO_BYTES), contra a foto-bomba (um zip pequeno com uma "foto" de centenas de MB).
          MAX_DECOMPRESSED_BYTES = 50_000_000
          MAX_EXTRAIDO_BYTES = 200_000_000
          # #3998 — as células que os blocos montam, com o vazio entre uma e outra da mesma linha (a coluna de cada uma): 10 milhões
          # passa de qualquer planilha que caiba no teto de caracteres. A planilha de poucos KB com uma célula em A e outra em XFD
          # em cada linha seriam bilhões; passou, a planilha vai pelo texto, sem blocos, como a que passa do orçamento deles.
          MAX_CELULAS = 10_000_000
          ENTRE_AS_CELULAS = ' | '.freeze
          VAZIA = ''.freeze
          LIDOS_PELO_ROO = %w[.xml .rels].freeze
          # #3998 — o XML de cada aba, conferido antes de abrir (#em_fluxo?).
          ABAS_NO_ZIP = 'xl/worksheets/'.freeze
          ELEMENTO = Nokogiri::XML::Reader::TYPE_ELEMENT
          LINHA_E_CELULA = %w[row c].freeze
          FOTOS_DO_ROO = 'media/image'.freeze
          FORMATO_DA_DATA = '%d/%m/%Y'.freeze
          FORMATO_DA_DATA_E_HORA = '%d/%m/%Y %H:%M'.freeze
          # Casas decimais que sobram do ponto flutuante (406.21000000000004 -> 406.21).
          CASAS = 10

          def extract
            ensure_gem!
            # rescue de Roo/Zip só DEPOIS do ensure_gem!: com a gem ausente, ensure_gem! levanta
            # UnsupportedFormat e as constantes `Roo`/`Zip` (indefinidas) não são avaliadas.
            begin
              with_tempfile do |path|
                fluxo = conferir!(path)
                # O link de uma célula não muda o texto dela; sem ele, o Roo não monta a aba inteira para achar os links.
                book = Roo::Spreadsheet.open(path, extension: :xlsx, no_hyperlinks: true)
                texto = texto_das_abas(book, fluxo)
                # #3998 — o texto para em MAX_CARACTERES, com o aviso ao dono; cortado, os blocos (da planilha inteira) passariam
                # do teto, e o corte vai pelo texto lido, como no CSV. A planilha lida pela aba montada vai pelo texto.
                lido = no_teto_de_caracteres(texto)
                entregar_blocos(referencia: texto) { blocos_da_planilha(abas(book)) } if fluxo && lido.equal?(texto)
                lido
              end
            rescue Roo::Error, Zip::Error => e
              raise ExtractionError, "xlsx_parse_failed: #{e.message}"
            end
          end

          private

          # O tamanho, antes de o Roo abrir; e se as abas se leem em fluxo (#em_fluxo?).
          def conferir!(path)
            Zip::File.open(path) do |zip|
              conferir_tamanho!(zip)
              zip.entries.select { |entry| entry.name.start_with?(ABAS_NO_ZIP) && entry.name.end_with?('.xml') }.all? { |entry| em_fluxo?(entry) }
            end
          end

          def conferir_tamanho!(zip)
            lidas = zip.entries.select { |entry| entry.name.end_with?(*LIDOS_PELO_ROO) }.sum(&:size)
            fotos = zip.entries.select { |entry| entry.name.include?(FOTOS_DO_ROO) }.sum(&:size)
            raise ExtractionError, 'xlsx_too_large' if lidas > MAX_DECOMPRESSED_BYTES || lidas + fotos > MAX_EXTRAIDO_BYTES
          end

          # #3998 — a leitura em fluxo do Roo acha a linha pelo nome exato (`row`) e a coluna pelo `r` de cada célula. O Excel, o
          # LibreOffice e o Google escrevem assim; há sistemas que põem prefixo (`x:row`, que a leitura em fluxo não vê: a aba
          # sairia vazia) ou deixam a célula sem `r` (que ela não lê). Lê o começo da aba, até a primeira célula, e responde se
          # a leitura em fluxo serve. Não servindo, a aba é montada pelo Roo, como antes do #3998.
          def em_fluxo?(entry)
            Nokogiri::XML::Reader(entry.get_input_stream).each do |no|
              next unless no.node_type == ELEMENTO && LINHA_E_CELULA.include?(no.local_name)
              return false if no.prefix.present?
              return no.attribute('r').present? if no.local_name == 'c'
            end
            true
          end

          # Cada aba com o NOME DELA num cabeçalho markdown (o Chunker reconhece "## x" como heading e o herda em cada chunk do
          # corpo -> preserva o contexto da aba), seguido das linhas, as células separadas por " | ". A aba e a linha sem nada
          # escrito ficam de fora.
          # #3998 — uma linha por vez e só as células que estão no arquivo, e a leitura para assim que passa do teto de caracteres.
          # Em fluxo, o Roo nem monta a aba na memória (a planilha de 46 MB de XML com uma célula perdida em A1048576 levava 18 s
          # e 1,2 GB, e falhava pela grade). O texto é o de antes: o valor de cada célula, como o Roo o dá.
          def texto_das_abas(book, fluxo)
            linhas = []
            tamanho = 0
            book.sheets.each do |sheet|
              cabecalho = "## #{sheet}"
              cada_linha(book, sheet, fluxo) do |celulas|
                linha = celulas.map { |celula| celula.value.to_s.strip }.reject(&:empty?).join(ENTRE_AS_CELULAS)
                next if linha.empty?

                novas = [cabecalho, linha].compact
                linhas.concat(novas)
                tamanho += novas.sum { |texto| texto.length + 1 }
                cabecalho = nil
                # `tamanho` conta a quebra depois da última linha, que o texto juntado não tem: para só quando ele passa do teto,
                # e o corte (#no_teto_de_caracteres) sempre acontece, com o aviso.
                return linhas.join("\n") if tamanho - 1 > MAX_CARACTERES
              end
            end
            linhas.join("\n")
          end

          # As células de cada linha, na ordem: em fluxo, como estão no arquivo; senão, da aba montada pelo Roo (sem o prefixo e
          # com a coluna deduzida), só as que existem, sem a grade da primeira à última.
          def cada_linha(book, sheet, fluxo, &)
            return book.each_row_streaming(sheet: sheet, &) if fluxo

            book.sheet_for(sheet).cells.sort_by(&:first).chunk_while { |(antes, _), (depois, _)| antes.row == depois.row }
                .each { |linha| yield linha.map(&:last) }
          end

          # [[aba, [[número da linha, [texto de cada célula]], ...]], ...]: a célula na coluna dela (pad_cells), a vazia ''.
          # O Roo não devolve a linha vazia (ela não existe no arquivo): o pulo no número vira uma linha vazia, que separa
          # uma tabela da outra.
          def abas(book)
            @celulas_montadas = 0
            book.sheets.map { |sheet| [sheet.to_s.strip, linhas_da_aba(book, sheet)] }
          end

          def linhas_da_aba(book, sheet)
            linhas = []
            book.each_row_streaming(sheet: sheet, pad_cells: true) do |celulas|
              numero = celulas.compact.first&.coordinate&.row
              next unless numero

              contar_celulas!(celulas.size)
              linhas << [numero - 1, []] if linhas.any? && numero > linhas.last.first + 1
              linhas << [numero, celulas.map { |celula| texto_da_celula(celula) }]
            end
            linhas
          end

          # A linha vem com o vazio até a coluna de cada célula (pad_cells): a conta para antes de a grade virar bilhões.
          def contar_celulas!(quantas)
            @celulas_montadas += quantas
            return if @celulas_montadas <= MAX_CELULAS

            raise Autonomia::Agents::Knowledge::CortePorSecao::AcimaDoOrcamento, "#{@celulas_montadas} células, teto de #{MAX_CELULAS}"
          end

          # A célula vazia é a mesma string: a grade de milhões de vazios não vira milhões de objetos.
          def texto_da_celula(celula)
            return VAZIA if celula.nil? || celula.value.nil?

            texto = case celula
                    when Roo::Excelx::Cell::Number then numero(celula)
                    when Roo::Excelx::Cell::Date then celula.value.strftime(FORMATO_DA_DATA)
                    # A hora é filha da data e hora no Roo: vem antes dela.
                    when Roo::Excelx::Cell::Time, Roo::Excelx::Cell::Boolean then celula.formatted_value
                    when Roo::Excelx::Cell::DateTime then celula.value.strftime(FORMATO_DA_DATA_E_HORA)
                    else celula.value
                    end
            texto.to_s.split.join(' ')
          end

          # O número como guardado: inteiro sem ".0", decimal sem o ruído do ponto flutuante; a porcentagem, com o "%".
          def numero(celula)
            valor = celula.value
            return valor.to_s unless valor.is_a?(Numeric)
            return celula.formatted_value if celula.format.to_s.include?('%')
            return valor.to_i.to_s if valor.is_a?(Float) && valor.finite? && valor == valor.round

            valor.is_a?(Float) ? valor.round(CASAS).to_s : valor.to_s
          end

          def ensure_gem!
            require 'roo'
          rescue LoadError
            raise UnsupportedFormat, 'xlsx_support_unavailable'
          end
        end
      end
    end
  end
end
