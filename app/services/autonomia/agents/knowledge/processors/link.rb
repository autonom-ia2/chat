module Autonomia
  module Agents
    module Knowledge
      module Processors
        # link: baixa UMA página (a url dada — sem crawl recursivo na v1) via SafeFetch/SsrfFilter,
        # que resolve uma vez, REJEITA faixas privadas/loopback/link-local/metadata e CONECTA no IP
        # validado (sem TOCTOU/DNS-rebinding), re-valida cada redirect por hop e faz streaming com
        # teto de bytes (sem bufferizar a página inteira). Extrai o texto visível com Nokogiri.
        class Link < Base
          MAX_BYTES = 5_000_000 # teto defensivo p/ páginas gigantes (aplicado durante o streaming)
          # SafeFetch valida content-type; HTML/texto são os aceitáveis para ingestão de página.
          ALLOWED_TYPE_PREFIXES = %w[text/ application/xhtml].freeze
          ALLOWED_TYPES = %w[application/xhtml+xml application/xml application/json].freeze
          NON_CONTENT = %w[script style noscript template svg iframe nav footer header].freeze
          BLOCK_TAGS = %w[address article aside blockquote dd details div dl dt figcaption figure form h1 h2 h3 h4 h5 h6
                          hr li main ol p pre section summary table title tr ul].freeze
          # Quebra de linha, tab e espaço não separável (U+00A0) do código-fonte valem um espaço comum (fora de <pre>).
          SOURCE_WHITESPACE = "\r\n\t\u00A0".freeze
          HTML_TYPES = %w[text/html application/xhtml+xml].freeze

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

          # Busca SSRF-safe e com cap de memória. SafeFetch faz o streaming p/ um tempfile e levanta
          # FileTooLargeError ao passar do MAX_BYTES (nunca carrega a página inteira na memória).
          def fetch_text(url)
            SafeFetch.fetch(
              url,
              max_bytes: MAX_BYTES,
              headers: { 'User-Agent' => 'AutonomiaAgentBot/1.0' },
              allowed_content_type_prefixes: ALLOWED_TYPE_PREFIXES,
              allowed_content_types: ALLOWED_TYPES
            ) { |result| page_text(result.tempfile.read, result.content_type) }
          end

          def target_url
            @source.external_link.presence || @source.reference
          end

          # Só HTML passa pela separação de blocos; texto, JSON e XML seguem como antes, com as quebras de linha do
          # próprio arquivo (#3531).
          def page_text(body, content_type)
            return visible_text(body) if HTML_TYPES.include?(content_type)

            doc = Nokogiri::HTML(body)
            doc.search(*NON_CONTENT).remove
            doc.text.gsub(/[ \t]+/, ' ').gsub(/\n{2,}/, "\n\n").strip
          end

          # #3531: doc.text grudava os blocos ("repetitivo.Quem decide é você.Eu começo"). Pela árvore do Nokogiri, a
          # quebra de linha do código-fonte vira espaço (menos em <pre>) e cada bloco vira um parágrafo.
          def visible_text(html)
            doc = Nokogiri::HTML(html)
            doc.search(*NON_CONTENT).remove
            doc.xpath('//text()[not(ancestor::pre)]').each do |node|
              node.content = node.content.tr(SOURCE_WHITESPACE, '    ')
            end
            mark_blocks(doc)
            paragraphs(doc.text)
          end

          # <br> vira quebra de linha, as células de uma linha de tabela ficam separadas por " | " e cada bloco ganha uma
          # linha em branco antes e depois.
          def mark_blocks(doc)
            doc.css('br').each { |node| node.replace(doc.create_text_node("\n")) }
            doc.css('td, th').each { |node| node.add_next_sibling(doc.create_text_node(' | ')) }
            doc.css(BLOCK_TAGS.join(',')).each do |node|
              node.add_previous_sibling(doc.create_text_node("\n\n"))
              node.add_next_sibling(doc.create_text_node("\n\n"))
            end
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
