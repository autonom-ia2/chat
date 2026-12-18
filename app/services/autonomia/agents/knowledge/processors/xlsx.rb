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
          # A grade de uma aba (linhas × colunas, da primeira à última célula): 10 milhões passa de qualquer planilha que
          # caiba no teto de caracteres.
          MAX_CELULAS = 10_000_000
          LIDOS_PELO_ROO = %w[.xml .rels].freeze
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
              blocks = []
              with_tempfile do |path|
                conferir_tamanho!(path)
                book = Roo::Spreadsheet.open(path, extension: :xlsx)
                book.sheets.each { |sheet| blocks.concat(block_for(book, sheet)) }
                texto = blocks.join("\n")
                entregar_blocos(referencia: texto) { blocos_da_planilha(abas(book)) }
                texto
              end
            rescue Roo::Error, Zip::Error => e
              raise ExtractionError, "xlsx_parse_failed: #{e.message}"
            end
          end

          private

          def conferir_tamanho!(path)
            Zip::File.open(path) do |zip|
              lidas = zip.entries.select { |entry| entry.name.end_with?(*LIDOS_PELO_ROO) }.sum(&:size)
              fotos = zip.entries.select { |entry| entry.name.include?(FOTOS_DO_ROO) }.sum(&:size)
              raise ExtractionError, 'xlsx_too_large' if lidas > MAX_DECOMPRESSED_BYTES || lidas + fotos > MAX_EXTRAIDO_BYTES
            end
          end

          # Bloco de uma aba: cabeçalho markdown com o NOME DA ABA (o Chunker reconhece "## x" como
          # heading e o herda em cada chunk do corpo -> preserva o contexto da aba) seguido das
          # linhas. Aba vazia é ignorada (não polui com heading sem corpo): sem célula, o Roo não tem última linha e o to_a
          # quebraria a leitura da planilha inteira.
          def block_for(book, sheet)
            rows = rows_for(book, sheet)
            return [] if rows.empty?

            ["## #{sheet}", *rows]
          end

          # Uma linha por vez, e a grade conferida antes (#3991): o Roo monta cada linha da primeira à última coluna, e a
          # planilha de poucos KB com uma célula em A1 e outra em XFD1048576 seriam bilhões de células.
          def rows_for(book, sheet)
            aba = book.sheet(sheet)
            return [] if aba.last_row.nil?

            area = (aba.last_row - aba.first_row + 1) * (aba.last_column - aba.first_column + 1)
            raise ExtractionError, 'xlsx_too_large' if area > MAX_CELULAS

            (aba.first_row..aba.last_row).filter_map do |numero|
              cells = aba.row(numero).map { |cell| cell.to_s.strip }.reject(&:empty?)
              cells.join(' | ') if cells.any?
            end
          end

          # [[aba, [[número da linha, [texto de cada célula]], ...]], ...]: a célula na coluna dela (pad_cells), a vazia ''.
          # O Roo não devolve a linha vazia (ela não existe no arquivo): o pulo no número vira uma linha vazia, que separa
          # uma tabela da outra.
          def abas(book)
            book.sheets.map { |sheet| [sheet.to_s.strip, linhas_da_aba(book, sheet)] }
          end

          def linhas_da_aba(book, sheet)
            linhas = []
            book.each_row_streaming(sheet: sheet, pad_cells: true) do |celulas|
              numero = celulas.compact.first&.coordinate&.row
              next unless numero

              linhas << [numero - 1, []] if linhas.any? && numero > linhas.last.first + 1
              linhas << [numero, celulas.map { |celula| texto_da_celula(celula) }]
            end
            linhas
          end

          def texto_da_celula(celula)
            return '' if celula.nil? || celula.value.nil?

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
