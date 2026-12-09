module Autonomia
  module Agents
    module Knowledge
      module Processors
        # xlsx: leitura de planilha via gem `roo` -> linhas em texto CSV-like (uma linha por linha
        # da planilha, células separadas por " | "). A gem é opcional neste fork — se ausente,
        # degrada p/ UnsupportedFormat (fonte vira `failed`), sem bloquear o release.
        class Xlsx < Base
          # #3541 — teto do XML descomprimido (anti zip-bomb), o mesmo do Word e do PowerPoint: a planilha que chega por link
          # (ou pela tela) não abre no Roo se, expandida, passar disto. O rubyzip confere o tamanho declarado ao extrair.
          MAX_DECOMPRESSED_BYTES = 50_000_000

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
              end
              blocks.join("\n")
            rescue Roo::Error, Zip::Error => e
              raise ExtractionError, "xlsx_parse_failed: #{e.message}"
            end
          end

          private

          def conferir_tamanho!(path)
            Zip::File.open(path) do |zip|
              raise ExtractionError, 'xlsx_too_large' if zip.entries.sum(&:size) > MAX_DECOMPRESSED_BYTES
            end
          end

          # Bloco de uma aba: cabeçalho markdown com o NOME DA ABA (o Chunker reconhece "## x" como
          # heading e o herda em cada chunk do corpo -> preserva o contexto da aba) seguido das
          # linhas. Aba vazia é ignorada (não polui com heading sem corpo).
          def block_for(book, sheet)
            rows = rows_for(book, sheet)
            return [] if rows.empty?

            ["## #{sheet}", *rows]
          end

          def rows_for(book, sheet)
            book.sheet(sheet).to_a.filter_map do |row|
              cells = row.map { |cell| cell.to_s.strip }.reject(&:empty?)
              cells.join(' | ') if cells.any?
            end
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
