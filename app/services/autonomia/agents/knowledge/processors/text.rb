module Autonomia
  module Agents
    module Knowledge
      module Processors
        # txt e md: leitura direta dos bytes anexados. Para md aplica um strip leve de marcação
        # (cabeçalhos, ênfase, links) — o conteúdo textual é o que importa p/ embeddings.
        class Text < Base
          def extract
            text = utf8(download_bytes.to_s)
            @source.source_type == 'md' ? strip_markdown(text) : text
          end

          private

          # #3531: TXT/MD fora de UTF-8 (o salvo no Windows) vem em Windows-1252; o scrub apagava todo acento
          # ("Proteção" virava "Proteo"). Os poucos bytes que nem o Windows-1252 define são descartados.
          def utf8(bytes)
            text = bytes.dup.force_encoding(Encoding::UTF_8)
            return text if text.valid_encoding?

            bytes.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: '')
          end

          def strip_markdown(text)
            text
              .gsub(/^\#{1,6}\s*/, '')                       # cabeçalhos
              .gsub(/(\*\*|__|\*|_|`)/, '')                  # ênfase / inline code
              .gsub(/!?\[([^\]]*)\]\([^)]*\)/, '\1')         # links/imagens -> texto
              .gsub(/^\s{0,3}>\s?/, '')                      # blockquotes
          end
        end
      end
    end
  end
end
