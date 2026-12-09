module Autonomia
  module Agents
    module Knowledge
      module Processors
        # Interface comum dos processadores: #initialize(source) + #extract -> String.
        # Oferece helpers p/ ler o arquivo anexado (ActiveStorage) da fonte e p/ sinalizar formato
        # não suportado (gem ausente) de forma uniforme (-> source vira `failed` com msg clara).
        class Base
          class UnsupportedFormat < StandardError; end
          class ExtractionError < StandardError; end
          # #3536 — a flag dos formatos além do PDF; o PDF segue na rag_corte_por_estrutura (Pdf#registrar_blocos).
          FLAG_DOS_FORMATOS = 'rag_corte_formatos'.freeze

          def initialize(source)
            @source = source
          end

          # Subclasses sobrescrevem. Retorna o texto bruto extraído (String).
          def extract
            raise NotImplementedError
          end

          private

          # #1431 (F1, PR 2a #3536) — a porta dos blocos para o corte por seção (Knowledge::CortePorSecao), a mesma para
          # todo formato: material da base de um agente (Source#blocos=), fora da Lia (instrução mantida) e do Guia
          # (system_key), com a flag do formato na conta (rag_corte_formatos; o PDF passa a rag_corte_por_estrutura). O
          # anexo da conversa e o Guia (sem agente) e a flag desligada ficam com o texto de antes, sem blocos. O bloco vem
          # do próprio formato, e o texto devolvido não muda.
          def entregar_blocos(flag: FLAG_DOS_FORMATOS)
            return unless estrutura_ligada?(flag)

            blocos = yield
            @source.blocos = blocos if blocos.present?
          end

          def estrutura_ligada?(flag = FLAG_DOS_FORMATOS)
            return false unless @source.respond_to?(:blocos=) && @source.respond_to?(:account) && agente_da_base?

            @source.account&.feature_enabled?(flag) == true
          end

          def agente_da_base?
            agente = @source.respond_to?(:agent) ? @source.agent : nil
            agente.present? && agente.instrucao_mantida? != true && agente.config.to_h['system_key'].blank?
          end

          # Verdadeiro se há um arquivo ActiveStorage anexado à fonte.
          def attached?
            @source.respond_to?(:file) && @source.file.respond_to?(:attached?) && @source.file.attached?
          end

          # Bytes do arquivo anexado. Levanta ExtractionError se não houver anexo.
          def download_bytes
            raise ExtractionError, 'missing_attachment' unless attached?

            @source.file.download
          end

          # Caminho temporário em disco do anexo (alguns parsers precisam de File/path).
          # Cede o bloco com o path e remove o tmpfile ao fim.
          # #1426 (revisão adversarial) — a extensão sai do tipo do material (lista fechada), nunca do nome que o cliente
          # mandou; quem já baixou e conferiu os bytes os passa (`bytes:`), e o disco recebe exatamente o que foi conferido.
          def with_tempfile(bytes: nil, extensao: ".#{@source.source_type}")
            raise ExtractionError, 'missing_attachment' unless attached?

            file = Tempfile.new(['autonomia_source', extensao])
            file.binmode
            file.write(bytes || @source.file.download)
            file.flush
            file.rewind
            yield file.path
          ensure
            file&.close
            file&.unlink
          end
        end
      end
    end
  end
end
