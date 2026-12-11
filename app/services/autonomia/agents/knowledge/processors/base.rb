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

          # #3541 — o formato que o #extract leu, para o Ingestor cortar por ele. O Link diz o do arquivo a que levou.
          def tipo_lido
            @source.source_type.to_s
          end

          # #3540 — quantas páginas o arquivo tem, quando o formato sabe (o PDF), para o aviso do teto de trechos do Ingestor.
          def paginas_total
            nil
          end

          private

          # #1431 (F1, PR 2a #3536) — a porta dos blocos para o corte por seção (Knowledge::CortePorSecao), a mesma para
          # todo formato: material da base de um agente (Source#blocos=), fora da Lia (instrução mantida) e do Guia
          # (system_key), com a flag do formato na conta (rag_corte_formatos; o PDF passa a rag_corte_por_estrutura). O
          # anexo da conversa e o Guia (sem agente) e a flag desligada ficam com o texto de antes, sem blocos. O bloco vem
          # do próprio formato, e o texto devolvido não muda.
          # #3536 — com `referencia` (o texto devolvido), os blocos gastam um orçamento enquanto montam (#gastar!), o mesmo
          # do corte por seção para esse texto (CortePorSecao.orcamento_para): o arquivo que chega de fora não multiplica o
          # texto (a chave repetida em cada campo, o endereço repetido em cada link, o título da coluna em cada fileira)
          # antes de o corte conferir. Passou, nenhum bloco: o material vai ao Chunker pelo texto, como sem a flag, e o log
          # diz quanto. Quem lê o texto aos poucos (o PPTX, slide a slide) passa em `a_ler` o máximo que o texto ainda não
          # lido pode ter (o tamanho do XML), e troca a previsão pelo lido com #lido_para_o_orcamento: o orçamento já nasce
          # do documento inteiro, e no fim vale o do texto lido de fato.
          def entregar_blocos(flag: FLAG_DOS_FORMATOS, referencia: nil, a_ler: 0)
            return unless estrutura_ligada?(flag)

            @orcamento_dos_blocos = { gasto: 0, lido: referencia.length, a_ler: a_ler } if referencia
            blocos = yield
            gastar!('')
            @source.blocos = blocos if blocos.present?
          rescue Autonomia::Agents::Knowledge::CortePorSecao::AcimaDoOrcamento => e
            medida = { source_id: @source.id, formato: @source.source_type, motivo: e.message }
            Rails.logger.warn("[autonomia] blocos_acima_do_orcamento #{medida.to_json}")
            nil
          ensure
            @orcamento_dos_blocos = nil
          end

          # Devolve o próprio texto, para quem monta o bloco gastar e usar na mesma linha. Sem orçamento, não conta.
          def gastar!(texto)
            orcamento = @orcamento_dos_blocos
            return texto if orcamento.nil?

            orcamento[:gasto] += texto.length
            limite = Autonomia::Agents::Knowledge::CortePorSecao.orcamento_para(orcamento[:lido] + orcamento[:a_ler])
            return texto if orcamento[:gasto] <= limite

            raise Autonomia::Agents::Knowledge::CortePorSecao::AcimaDoOrcamento, "#{orcamento[:gasto]} caracteres, orçamento de #{limite}"
          end

          # `previsto`: o que tinha sido reservado em `a_ler` para este pedaço do texto.
          def lido_para_o_orcamento(texto, previsto)
            return if @orcamento_dos_blocos.nil?

            @orcamento_dos_blocos[:lido] += texto.to_s.length
            @orcamento_dos_blocos[:a_ler] -= previsto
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
