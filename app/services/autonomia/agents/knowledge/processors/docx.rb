module Autonomia
  module Agents
    module Knowledge
      module Processors
        # docx: um .docx é um zip com word/document.xml. Abre o zip (gem `rubyzip`), lê o XML do
        # documento e extrai os nós de texto `w:t` via Nokogiri, inserindo quebras por parágrafo.
        # Se `rubyzip` não estiver disponível, degrada p/ UnsupportedFormat (fonte vira `failed`).
        class Docx < Base
          include DocxBlocos

          DOCUMENT_PATH = 'word/document.xml'.freeze
          NS = { 'w' => 'http://schemas.openxmlformats.org/wordprocessingml/2006/main' }.freeze
          MAX_DECOMPRESSED_BYTES = 50_000_000 # teto do XML descomprimido (anti zip-bomb)

          def extract
            ensure_gem!
            # rescue de Zip::Error só DEPOIS do ensure_gem!: se a gem estiver ausente, ensure_gem!
            # levanta UnsupportedFormat e a constante `Zip` (indefinida) não chega a ser avaliada.
            begin
              xml, estilos = read_document_xml
              doc = Nokogiri::XML(xml)
              # #1431 (PR 2a) — com a flag, os blocos pela estrutura do Word (DocxBlocos); o texto é o de antes.
              texto = blocks_text(doc)
              entregar_blocos(referencia: texto) { blocos_do_docx(doc, estilos) }
              texto
            rescue Zip::Error => e
              raise ExtractionError, "docx_parse_failed: #{e.message}"
            end
          end

          private

          # Percorre parágrafos (w:p) e tabelas (w:tbl) na ORDEM do documento. Parágrafos DENTRO de
          # tabelas (w:tc//w:p) são excluídos do fluxo de parágrafos (`[not(ancestor::w:tbl)]`) p/ não
          # duplicar as células — cada linha da tabela vira "célula | célula | célula" (o Chunker
          # reconhece " | " como registro tabular).
          def blocks_text(doc)
            nodes = doc.xpath('//w:p[not(ancestor::w:tbl)] | //w:tbl', NS)
            nodes.map { |node| node.name == 'tbl' ? table_text(node) : paragraph_text(node) }
                 .reject(&:empty?).join("\n")
          end

          def paragraph_text(para)
            para.xpath('.//w:t', NS).map(&:text).join.strip
          end

          # Cada w:tr (linha) -> "c1 | c2 | c3"; cada w:tc (célula) junta o texto de seus w:p.
          def table_text(table)
            table.xpath('.//w:tr', NS).filter_map do |row|
              cells = row.xpath('./w:tc', NS).map { |cell| cell_text(cell) }
              cells.join(' | ') if cells.any? { |cell| !cell.empty? }
            end.join("\n")
          end

          def cell_text(cell)
            cell.xpath('.//w:p', NS).map { |para| paragraph_text(para) }.reject(&:empty?).join(' ')
          end

          # [document.xml, styles.xml]. O styles.xml (o nível de cada estilo de título) só é lido quando os blocos vão
          # ser entregues.
          def read_document_xml
            with_tempfile do |path|
              Zip::File.open(path) do |zip|
                entry = zip.find_entry(DOCUMENT_PATH)
                raise ExtractionError, 'docx_missing_document' if entry.nil?

                [read_entry(entry), (ler_estilos(zip, entry.size) if estrutura_ligada?)]
              end
            end
          end

          # Cap pelo tamanho DESCOMPRIMIDO declarado antes de ler (anti zip-bomb): um .docx de poucos KB pode declarar
          # GBs de document.xml.
          def read_entry(entry)
            raise ExtractionError, 'docx_too_large' if entry.size > MAX_DECOMPRESSED_BYTES

            entry.get_input_stream.read(MAX_DECOMPRESSED_BYTES).to_s.force_encoding('UTF-8')
          end

          # O styles.xml é opcional: acima do que sobra do teto (o document.xml e ele dividem um só), os títulos saem pelos
          # nomes internos dos estilos, e o material não falha por isso.
          def ler_estilos(zip, lido)
            entry = zip.find_entry(STYLES_PATH)
            read_entry(entry) if entry && lido + entry.size <= MAX_DECOMPRESSED_BYTES
          end

          def ensure_gem!
            require 'zip'
          rescue LoadError
            raise UnsupportedFormat, 'docx_support_unavailable'
          end
        end
      end
    end
  end
end
