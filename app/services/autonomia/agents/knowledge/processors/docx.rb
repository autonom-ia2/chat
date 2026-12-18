module Autonomia
  module Agents
    module Knowledge
      module Processors
        # docx: um .docx é um zip com word/document.xml. Abre o zip (gem `rubyzip`), lê o XML do
        # documento e extrai os nós de texto `w:t` via Nokogiri, inserindo quebras por parágrafo.
        # Se `rubyzip` não estiver disponível, degrada p/ UnsupportedFormat (fonte vira `failed`).
        #
        # #3540 — o document.xml é lido em fluxo (Nokogiri::XML::Reader): só o parágrafo ou a tabela da vez vira árvore na
        # memória. A árvore do documento inteiro custava ~20 bytes por byte de XML (medido no M4: 12 MB de XML, 321 MB), e no
        # teto antigo de 50 MB passava de 1 GB, acima do que a VPS tem livre. O texto para em MAX_CARACTERES; o que passar
        # fica de fora e o dono é avisado ("Parei em …").
        class Docx < Base
          include DocxBlocos

          DOCUMENT_PATH = 'word/document.xml'.freeze
          NS = { 'w' => 'http://schemas.openxmlformats.org/wordprocessingml/2006/main' }.freeze
          # #3540 — o XML percorrido, no máximo (anti zip-bomb: o arquivo sem texto não é lido para sempre), e o que uma
          # unidade sozinha pode ter: a tabela entra inteira na memória (o cabeçalho e as células mescladas pedem a tabela
          # toda), e a gigante para a leitura ali.
          MAX_XML = 500_000_000
          MAX_DA_UNIDADE = 4_000_000
          # A tabela acima de MAX_DA_UNIDADE (~2.500 linhas) e o XML que o leitor em fluxo não aceita (um byte de controle que o
          # Word não grava, mas outro programa grava; a árvore se recupera dele) eram lidos pela árvore do documento inteiro. No
          # Word de até este tamanho de XML, continuam assim, sem os blocos (o material vai ao Chunker, como sem a flag).
          # Medido no M4 com uma tabela de preços sintética: 4 MB de XML (a tabela sozinha, no fluxo), 270–300 MB de pico; 8 MB
          # em árvore, 370 MB; 12 MB, 450 MB, o que duas leituras juntas não cabem na VPS.
          MAX_EM_ARVORE = 8_000_000
          # O styles.xml (o nível de cada estilo de título) é lido inteiro, até este tamanho; acima, os títulos saem pelos
          # nomes internos dos estilos.
          MAX_DOS_ESTILOS = 2_000_000
          UNIDADES = %w[p tbl].freeze
          ELEMENTO = Nokogiri::XML::Reader::TYPE_ELEMENT

          def extract
            ensure_gem!
            # rescue de Zip::Error só DEPOIS do ensure_gem!: se a gem estiver ausente, ensure_gem!
            # levanta UnsupportedFormat e a constante `Zip` (indefinida) não chega a ser avaliada.
            begin
              with_tempfile { |path| Zip::File.open(path) { |zip| ler_documento(zip) } }
            rescue Zip::Error => e
              raise ExtractionError, "docx_parse_failed: #{e.message}"
            end
          end

          # O texto devolvido é só uma parte do Word (#3991): o XML quebrou no meio, ou a leitura parou no teto.
          def parcial? = @cortado.present?

          private

          # #1431 (PR 2a) — com a flag, os blocos pela estrutura do Word (DocxBlocos) saem na mesma leitura do texto, e o
          # orçamento deles nasce do máximo que o texto pode ter (o XML, até o teto) e fica com o lido no fim, como no PPTX.
          def ler_documento(zip)
            entry = zip.find_entry(DOCUMENT_PATH)
            raise ExtractionError, 'docx_missing_document' if entry.nil?

            @textos = []
            @tamanho = 0
            @cortado = nil
            lido = false
            a_ler = [entry.size, MAX_CARACTERES].min
            entregar_blocos(referencia: '', a_ler: a_ler) do
              lido = true
              blocos = percorrer(entry, ler_estilos(zip), blocos: true)
              lido_para_o_orcamento('', a_ler)
              blocos unless em_arvore?(entry)
            end
            percorrer(entry, nil, blocos: false) unless lido
            em_arvore?(entry) ? texto_em_arvore(entry) : texto_lido
          end

          def em_arvore?(entry)
            %i[unidade xml_quebrado].include?(@cortado) && entry.size <= MAX_EM_ARVORE
          end

          def texto_em_arvore(entry)
            medida = { source_id: (@source.id if @source.respond_to?(:id)), motivo: @cortado, xml: entry.size }
            Rails.logger.warn("[autonomia] docx_em_arvore #{medida.to_json}")
            @textos = nil
            no_teto_de_caracteres(blocks_text(Nokogiri::XML(entry.get_input_stream.read)))
          end

          def percorrer(entry, estilos, blocos:)
            @blocos = (preparar_blocos(estilos) if blocos)
            ler_unidades(LeituraLimitada.new(entry.get_input_stream, total: MAX_XML, por_unidade: MAX_DA_UNIDADE))
            fechar_lista(@blocos) if @blocos
            @blocos
          end

          # O XML cortado pelo teto (LeituraLimitada) ou quebrado levanta SyntaxError no meio: fica o que foi lido até ali.
          def ler_unidades(io)
            catch(:cheio) { unidades(io) { |unidade, do_corpo| acrescentar(unidade, do_corpo) } }
          rescue Nokogiri::XML::SyntaxError
            @cortado = io.parou || :xml_quebrado
          end

          # Cada parágrafo ou tabela que não está dentro de outro, na ordem do documento, com a árvore só dele. `do_corpo`:
          # entre o corpo e ela só há envoltórios (DocxBlocos::ENVOLTORIOS), como nos blocos de antes.
          def unidades(io, &)
            pilha = []
            pular = nil
            Nokogiri::XML::Reader(io).each do |no|
              next if pular && no.depth > pular

              pular = nil
              next unless unidade_do_corpo?(no, pilha)

              entregar(no, io, pilha, &)
              break if @cortado

              pular = no.depth unless no.empty_element?
            end
          end

          # Anota o elemento na pilha (os nomes de cima, por profundidade) e diz se ele é uma unidade direto no corpo.
          def unidade_do_corpo?(elemento, pilha)
            return false unless elemento.node_type == ELEMENTO

            pilha[elemento.depth] = elemento.local_name
            pilha.slice!((elemento.depth + 1)..)
            UNIDADES.include?(elemento.local_name) && pilha[1] == 'body'
          end

          def entregar(elemento, io, pilha)
            io.nova_unidade!
            unidade = fragmento(elemento, io)
            io.fim_da_unidade!
            yield unidade, pilha[2...-1].all? { |nome| ENVOLTORIOS.include?(nome) } if unidade
          end

          # A árvore só da unidade. O `outer_xml` da libxml já declara nela os namespaces de cima que ela usa. Nada aqui pede ao
          # leitor `namespaces` nem `attribute_nodes`: os dois expandem o nó, e no w:document isso leria o arquivo inteiro.
          # A unidade que passou do teto (LeituraLimitada) chega cortada: a leitura para antes dela. O XML quebrado no meio dela
          # pode vir sem nada (nil): fica o lido até ali.
          def fragmento(elemento, io)
            xml = elemento.outer_xml
            @cortado = io.parou || (:xml_quebrado if xml.nil?)
            return if @cortado

            aliviar_memoria(xml.bytesize)
            Nokogiri::XML(xml).root
          end

          def acrescentar(unidade, do_corpo)
            texto = blocks_text(unidade.document)
            return if texto.empty?

            throw :cheio if cheio?(texto)
            @textos << texto
            @tamanho += texto.length + 1
            return unless @blocos

            lido_para_o_orcamento(texto, 0)
            acrescentar_bloco(unidade) if do_corpo
          end

          # Passou de MAX_CARACTERES: a leitura para antes desta unidade. A primeira, sozinha acima do teto, entra cortada.
          def cheio?(texto)
            return false if @tamanho + texto.length <= MAX_CARACTERES

            @textos << texto[0, MAX_CARACTERES] if @textos.empty?
            @cortado = :caracteres
            true
          end

          # Os blocos acima do orçamento param ali; o texto segue até o fim (o material vai ao Chunker, como sem a flag).
          def acrescentar_bloco(unidade)
            acrescentar_elemento(@blocos, unidade)
          rescue Autonomia::Agents::Knowledge::CortePorSecao::AcimaDoOrcamento => e
            medida = { source_id: @source.id, formato: @source.source_type, motivo: e.message }
            Rails.logger.warn("[autonomia] blocos_acima_do_orcamento #{medida.to_json}")
            @blocos = nil
            @orcamento_dos_blocos = nil
          end

          # O Word cortado: com a flag, lido em parte, com o aviso. Sem a flag (o anexo da conversa, a Lia, o Guia), grande
          # demais. O XML quebrado acima de MAX_EM_ARVORE fica com o que se leu, sem o aviso de "longo demais" (não é o
          # caso). Diferente de antes, o XML de 50 a 500 MB com pouco texto é percorrido em fluxo (memória limitada, alguns
          # segundos), não recusado na hora.
          def texto_lido
            texto = @textos.join("\n")
            return texto if @cortado.nil?
            raise ExtractionError, (@cortado == :xml_quebrado ? 'docx_parse_failed' : 'docx_too_large') if texto.empty?
            return texto if @cortado == :xml_quebrado
            raise ExtractionError, 'docx_too_large' unless estrutura_ligada?

            registrar_parte_lida('parte', ate: texto.lines.last.to_s.strip.gsub(' | ', ', ').truncate(MAX_DO_ATE, separator: ' '))
            texto
          end

          # Percorre parágrafos (w:p) e tabelas (w:tbl) na ORDEM do documento. Parágrafos DENTRO de
          # tabelas (w:tc//w:p) são excluídos do fluxo de parágrafos (`[not(ancestor::w:tbl)]`) p/ não
          # duplicar as células — cada linha da tabela vira "célula | célula | célula" (o Chunker
          # reconhece " | " como registro tabular). #3540: `doc` é a árvore de uma unidade.
          def blocks_text(doc)
            nodes = doc.xpath('//w:p[not(ancestor::w:tbl)] | //w:tbl', NS)
            nodes.map { |node| node.name == 'tbl' ? table_text(node) : paragraph_text(node) }
                 .reject(&:empty?).join("\n")
          end

          def paragraph_text(para)
            para.xpath('.//w:t', NS).map(&:text).join.strip
          end

          # Cada w:tr (linha) -> "c1 | c2 | c3"; cada w:tc (célula) junta o texto de seus w:p. #3540: a célula dentro de um
          # controle de conteúdo (w:sdt) também conta.
          def table_text(table)
            table.xpath('.//w:tr', NS).filter_map do |row|
              cells = row.xpath('./w:tc | ./w:sdt/w:sdtContent/w:tc', NS).map { |cell| cell_text(cell) }
              cells.join(' | ') if cells.any? { |cell| !cell.empty? }
            end.join("\n")
          end

          def cell_text(cell)
            cell.xpath('.//w:p', NS).map { |para| paragraph_text(para) }.reject(&:empty?).join(' ')
          end

          # O styles.xml é opcional: acima de MAX_DOS_ESTILOS, os títulos saem pelos nomes internos dos estilos, e o material
          # não falha por isso.
          def ler_estilos(zip)
            entry = zip.find_entry(STYLES_PATH)
            entry.get_input_stream.read(MAX_DOS_ESTILOS).to_s.force_encoding('UTF-8') if entry && entry.size <= MAX_DOS_ESTILOS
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
