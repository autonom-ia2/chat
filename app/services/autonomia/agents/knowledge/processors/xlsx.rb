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
                conferir_tamanho!(path)
                book = Roo::Spreadsheet.open(path, extension: :xlsx)
                texto = texto_das_abas(book)
                # #3998 — o texto para em MAX_CARACTERES, com o aviso ao dono; cortado, os blocos (da planilha inteira) passariam
                # do teto, e o corte vai pelo texto lido, como no CSV.
                lido = no_teto_de_caracteres(texto)
                entregar_blocos(referencia: texto) { blocos_da_planilha(abas(book)) } if lido.equal?(texto)
                lido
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

          # Cada aba com o NOME DELA num cabeçalho markdown (o Chunker reconhece "## x" como heading e o herda em cada chunk do
          # corpo -> preserva o contexto da aba), seguido das linhas, as células separadas por " | ". A aba e a linha sem nada
          # escrito ficam de fora.
          # #3998 — em fluxo, uma linha por vez e só as células que estão no arquivo: o Roo não monta a aba inteira na memória
          # (a planilha de 46 MB de XML com uma célula perdida em A1048576 levava 18 s e 1,2 GB, e falhava pela grade), e a
          # leitura para assim que passa do teto de caracteres. O texto é o de antes: o valor de cada célula, como o Roo o dá.
          def texto_das_abas(book)
            linhas = []
            tamanho = 0
            book.sheets.each do |sheet|
              cabecalho = "## #{sheet}"
              book.each_row_streaming(sheet: sheet) do |celulas|
                linha = celulas.filter_map { |celula| celula.value.to_s.strip.presence }.join(ENTRE_AS_CELULAS)
                next if linha.empty?

                novas = [cabecalho, linha].compact
                linhas.concat(novas)
                tamanho += novas.sum { |texto| texto.length + 1 }
                cabecalho = nil
                return linhas.join("\n") if tamanho > MAX_CARACTERES
              end
            end
            linhas.join("\n")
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
