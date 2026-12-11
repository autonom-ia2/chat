module Autonomia
  module Agents
    module Knowledge
      module Processors
        # txt e md: leitura direta dos bytes anexados. Para md aplica um strip leve de marcação
        # (cabeçalhos, ênfase, links) — o conteúdo textual é o que importa p/ embeddings.
        # #3618 (PR 2c, #3536) — com a flag rag_corte_formatos, o TXT entrega blocos de parágrafo ao corte por seção: o
        # parágrafo é o que vem entre linhas em branco, e o corte junta parágrafos até o teto (desenho da F1). Nenhum título
        # é adivinhado: TXT não tem marcação de título, e a linha curta ou em maiúsculas não diz que é um. O parágrafo
        # maior que o trecho (o TXT sem linha em branco) vai linha por linha, para o corte dividir entre linhas, e não no
        # meio de uma lista.
        class Text < Base
          include TextoEmUtf8
          include Blocos

          def extract
            # #3540 — o txt e o md sem teto de leitura davam dezenas de milhares de trechos: param em MAX_CARACTERES.
            text = no_teto_de_caracteres(utf8(download_bytes.to_s))
            return strip_markdown(text) if @source.source_type == 'md'

            entregar_blocos(referencia: text) { blocos_do_texto(text) }
            text
          end

          private

          def strip_markdown(text)
            text
              .gsub(/^\#{1,6}\s*/, '')                       # cabeçalhos
              .gsub(/(\*\*|__|\*|_|`)/, '')                  # ênfase / inline code
              .gsub(/!?\[([^\]]*)\]\([^)]*\)/, '\1')         # links/imagens -> texto
              .gsub(/^\s{0,3}>\s?/, '')                      # blockquotes
          end

          def blocos_do_texto(text)
            paragrafos_do_texto(text).flat_map do |linhas|
              juntas = linhas.join("\n")
              next [bloco_de_paragrafo(juntas)] if juntas.length <= CortePorSecao::MAXIMO

              linhas.map { |linha| bloco_de_paragrafo(linha) }
            end
          end

          # Os grupos de linhas entre linhas em branco, sem os espaços das pontas de cada linha.
          def paragrafos_do_texto(text)
            text.each_line.map(&:strip).chunk_while { |anterior, linha| anterior.present? && linha.present? }
                .map(&:compact_blank).reject(&:empty?)
          end
        end
      end
    end
  end
end
