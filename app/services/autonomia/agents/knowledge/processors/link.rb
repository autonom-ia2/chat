module Autonomia
  module Agents
    module Knowledge
      module Processors
        # link: baixa UMA página (a url dada — sem crawl recursivo na v1) via SafeFetch/SsrfFilter,
        # que resolve uma vez, REJEITA faixas privadas/loopback/link-local/metadata e CONECTA no IP
        # validado (sem TOCTOU/DNS-rebinding), re-valida cada redirect por hop e faz streaming com
        # teto de bytes (sem bufferizar a página inteira). Extrai o texto visível com Nokogiri.
        # #3618 (PR 2c, #3536) — com a flag rag_corte_formatos, a página HTML entrega também os blocos da árvore do HTML ao
        # corte por seção (SiteBlocos); o texto devolvido segue o de antes, agora sem os textos grudados.
        class Link < Base
          include SiteBlocos

          MAX_BYTES = 5_000_000 # teto defensivo p/ páginas gigantes (aplicado durante o streaming)
          # #3541 — o link que leva a um PDF, Word ou planilha tem o teto do envio pela tela, também durante o download.
          MAX_BYTES_DO_ARQUIVO = Autonomia::Agents::Source::MAX_FILE_BYTES
          # Um servidor que goteja não prende o worker: com o teto do arquivo, o download inteiro tem prazo.
          TOTAL_TIMEOUT = 90
          # SafeFetch valida content-type; HTML/texto são os aceitáveis para ingestão de página.
          ALLOWED_TYPE_PREFIXES = %w[text/ application/xhtml].freeze
          ALLOWED_TYPES = %w[application/xhtml+xml application/xml application/json].freeze
          # O que é página fica com o teto de página (MAX_BYTES), já no download.
          PAGE_TYPE_PREFIXES = (ALLOWED_TYPE_PREFIXES + ALLOWED_TYPES).freeze
          # #3541 — o portão do que PODE ser um PDF, Word ou planilha (inclusive o servidor que os manda como binário, zip ou
          # "baixar", comum em site PHP). Quem decide o tipo são os bytes (ArquivoDoLink.tipo); vídeo e imagem continuam
          # recusados antes de baixar.
          FILE_TYPES = (ArquivoDoLink::TIPOS.keys + %w[application/x-pdf application/zip application/x-zip-compressed
                                                       application/octet-stream binary/octet-stream application/force-download
                                                       application/x-download application/download]).freeze
          NON_CONTENT = %w[script style noscript template svg iframe nav footer header].freeze
          BLOCK_TAGS = %w[address article aside blockquote dd details div dl dt figcaption figure form h1 h2 h3 h4 h5 h6
                          hr li main ol p pre section summary table title tr ul].freeze
          # Quebra de linha, tab e espaço não separável (U+00A0) do código-fonte valem um espaço comum (fora de <pre>).
          SOURCE_WHITESPACE = "\r\n\t\u00A0".freeze
          HTML_TYPES = %w[text/html application/xhtml+xml].freeze
          OCIDENTAIS = [Encoding::ISO_8859_1, Encoding::US_ASCII].freeze
          # O navegador procura o <meta charset> só no começo da página (WHATWG: 1024 bytes).
          INICIO_DO_META = 1024
          # Elemento seguido direto por outro elemento (o comentário entre eles não conta), fora de <pre>.
          IRMAOS_COLADOS = '//*[not(ancestor-or-self::pre)][following-sibling::node()[not(self::comment())][1][self::*]]'.freeze

          # #3541 — `arquivos: false` lê só página, como antes: a ferramenta do Guia (GuiaPagina) lê no meio do atendimento, onde
          # baixar 25 MB e passar OCR num PDF escaneado não cabem no turno.
          def initialize(source, arquivos: true)
            super(source)
            @arquivos = arquivos
          end

          # #3541 — o arquivo a que o link levou ('pdf', 'docx', 'xlsx', 'pptx'); a página segue 'link'.
          def tipo_lido
            @tipo_do_arquivo || super
          end

          def extract
            # Pré-check barato (esquema/host óbvio); a proteção AUTORITATIVA anti-SSRF é o SafeFetch.
            UrlGuard.new(target_url).validate!
            fetch_text(target_url)
          rescue UrlGuard::BlockedUrl, SafeFetch::UnsafeUrlError, SafeFetch::InvalidUrlError => e
            raise ExtractionError, "blocked_url: #{e.message}"
          rescue SafeFetch::FileTooLargeError
            raise ExtractionError, 'too_large'
          rescue SafeFetch::HttpError => e
            raise ExtractionError, "http_error: #{e.message}"
          rescue SafeFetch::UnsupportedContentTypeError => e
            raise ExtractionError, "unsupported_type: #{e.message}"
          rescue SafeFetch::Error => e
            raise ExtractionError, "fetch_failed: #{e.class.name.demodulize.underscore}"
          end

          private

          # Busca SSRF-safe e com cap de memória. SafeFetch faz o streaming p/ um tempfile e levanta FileTooLargeError ao
          # passar do teto do tipo anunciado (página MAX_BYTES, o resto MAX_BYTES_DO_ARQUIVO): nunca baixa tudo para medir.
          def fetch_text(url)
            SafeFetch.fetch(
              url,
              max_bytes: @arquivos ? MAX_BYTES_DO_ARQUIVO : MAX_BYTES,
              max_bytes_by_content_type: PAGE_TYPE_PREFIXES.index_with { MAX_BYTES },
              total_timeout: TOTAL_TIMEOUT,
              headers: { 'User-Agent' => 'AutonomiaAgentBot/1.0' },
              allowed_content_type_prefixes: ALLOWED_TYPE_PREFIXES,
              allowed_content_types: @arquivos ? ALLOWED_TYPES + FILE_TYPES : ALLOWED_TYPES
            ) { |result| ler(result) }
          end

          # #3541 — os bytes de um PDF, Word ou planilha vão ao processador do formato, mesmo que o servidor diga "página".
          # O resto só é lido como página quando o servidor diz que é; binário ou zip que não é documento, como antes.
          def ler(result)
            @tipo_do_arquivo = ArquivoDoLink.tipo(result.tempfile) if @arquivos
            return ArquivoDoLink.ler(@source, @tipo_do_arquivo, result.tempfile.read) if @tipo_do_arquivo
            raise ExtractionError, "unsupported_type: #{result.content_type}" unless pagina?(result.content_type)

            page_text(result.tempfile.read, result.content_type, result.charset)
          end

          def pagina?(content_type)
            ALLOWED_TYPE_PREFIXES.any? { |prefix| content_type.to_s.start_with?(prefix) } || ALLOWED_TYPES.include?(content_type)
          end

          def target_url
            @source.external_link.presence || @source.reference
          end

          # Só HTML passa pela separação de blocos; texto, JSON e XML seguem como antes, com as quebras de linha do
          # próprio arquivo (#3531).
          def page_text(body, content_type, charset)
            html = HTML_TYPES.include?(content_type)
            encoding = codificacao(body, charset, html: html)
            return visible_text(body, encoding) if html

            doc = Nokogiri::HTML(body, nil, encoding)
            doc.search(*NON_CONTENT).remove
            doc.text.gsub(/[ \t]+/, ' ').gsub(/\n{2,}/, "\n\n").strip
          end

          # #3531: doc.text grudava os blocos ("repetitivo.Quem decide é você.Eu começo"). Pela árvore do Nokogiri, a
          # quebra de linha do código-fonte vira espaço (menos em <pre>) e cada bloco vira um parágrafo.
          # #3618 — os blocos do corte por seção saem da mesma árvore, antes de as marcas do texto entrarem nela.
          def visible_text(html, encoding)
            doc = Nokogiri::HTML(html, nil, encoding)
            doc.search(*NON_CONTENT).remove
            doc.xpath('//text()[not(ancestor::pre)]').each do |node|
              node.content = node.content.tr(SOURCE_WHITESPACE, '    ')
            end
            doc.css('br').each { |node| node.replace(doc.create_text_node("\n")) }
            separar_irmaos(doc)
            texto = paragraphs(mark_blocks(doc.dup).text)
            entregar_blocos(referencia: texto) { blocos_do_site(doc) }
            texto
          end

          # #3618 — dois elementos lado a lado, sem nada entre eles no código (`<b>…esfria.</b><span>A mensagem…</span>`,
          # o botão seguido do texto), que a folha de estilo costuma mostrar um embaixo do outro: o texto deles grudava
          # ("esfria.A mensagem", "empresaNão sabe"). Um espaço entre os dois, decidido pela árvore, não pelo texto.
          def separar_irmaos(doc)
            doc.xpath(IRMAOS_COLADOS).each { |node| node.add_next_sibling(doc.create_text_node(' ')) }
          end

          # #3541 — o corpo chega em bytes (o tempfile do SafeFetch é binário, e o Marcel, ao olhar o tipo, também o deixa
          # assim). Como no navegador: vale o charset que o servidor anunciou; sem ele, num HTML, o <meta charset> dos
          # primeiros INICIO_DO_META bytes (o detector do Nokogiri); sem nenhum, UTF-8 quando os bytes são UTF-8 válido. Sem
          # nada, nil: o Nokogiri decide, como antes. Texto e JSON não têm meta: um "<meta charset>" escrito dentro deles não conta.
          def codificacao(body, charset, html:)
            (declarada(charset) || (declarada(meta_charset(body)) if html) || utf8(body))&.name
          end

          def meta_charset(body)
            Nokogiri::HTML4::EncodingReader.detect_encoding(body.byteslice(0, INICIO_DO_META))
          end

          # Nome desconhecido, binário ou só marcador (UTF-16 sem ordem) conta como não declarado; ISO-8859-1 e US-ASCII são
          # lidos como Windows-1252, como a web faz (o € e as aspas curvas do Windows não viram caractere de controle).
          def declarada(rotulo)
            return if rotulo.blank?

            encoding = Encoding.find(rotulo.to_s.strip)
            return if encoding.dummy? || encoding == Encoding::BINARY

            OCIDENTAIS.include?(encoding) ? Encoding::Windows_1252 : encoding
          rescue ArgumentError
            nil
          end

          def utf8(body)
            Encoding::UTF_8 if body.dup.force_encoding(Encoding::UTF_8).valid_encoding?
          end

          # As células de uma linha de tabela ficam separadas por " | " e cada bloco ganha uma linha em branco antes e
          # depois (o <br> já virou quebra de linha).
          def mark_blocks(doc)
            doc.css('td, th').each { |node| node.add_next_sibling(doc.create_text_node(' | ')) }
            doc.css(BLOCK_TAGS.join(',')).each do |node|
              node.add_previous_sibling(doc.create_text_node("\n\n"))
              node.add_next_sibling(doc.create_text_node("\n\n"))
            end
            doc
          end

          def paragraphs(text)
            text.split("\n\n").filter_map do |paragraph|
              lines = paragraph.split("\n").map { |line| line.split.join(' ').delete_suffix(' |') }
              lines.reject { |line| line.empty? || line == '|' }.join("\n").presence
            end.join("\n\n")
          end
        end
      end
    end
  end
end
