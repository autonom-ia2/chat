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
          # #3540 — o teto do texto lido do Word e do PowerPoint (decisão do Rodrigo, 11/12), e do texto (txt, md, json,
          # csv; decisão da coordenação, 11/12). O que passar fica de fora e o dono é avisado (#registrar_parte_lida).
          MAX_CARACTERES = 5_000_000
          # #3540 — o "Parei em …" do cartão: o último trecho lido, até este tamanho.
          MAX_DO_ATE = 80
          # #3540 — bytes de XML lidos entre um GC menor e outro (#aliviar_memoria). Medido no M4 com um Word sintético de 50 MB
          # (300 MB de XML, lido até o teto de texto): 50 KB dá ~25 s e pico de ~145 MB; 100 KB, ~19,5 s e ~120–145 MB; sem GC
          # forçado (ou de 1 MB para cima), ~19,5 s e ~250 MB.
          GC_A_CADA = 100_000
          # #3540 — o anexo que não é o ActiveStorage (o arquivo do link, o anexo do Guia, o upload do agente do post) também
          # entrega em pedaços no `download` com bloco (#with_tempfile), por aqui.
          PEDACO_DO_DOWNLOAD = 64 * 1024

          def self.em_pedacos(io)
            while (pedaco = io.read(PEDACO_DO_DOWNLOAD))
              yield pedaco
            end
          end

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

          # #3540 — a árvore de cada pedaço lido (a unidade do Word, o slide) é memória da libxml, que o GC do Ruby não vê: sem
          # ajuda, milhares delas esperam o próximo GC. Medido no M4 (RSS do processo, ~40 MB só de carregar o código): o Word
          # sintético de 200 MB de XML lido até os 5 milhões de caracteres foi de 223 MB a 104 MB com um GC menor a cada 50 KB
          # de XML, ~30% mais lento; o de 6 MB de XML, 94 MB, contra 152 MB da árvore inteira de antes. O GC menor só varre os
          # objetos novos, e é curto.
          def aliviar_memoria(bytes)
            @xml_sem_gc = @xml_sem_gc.to_i + bytes
            return if @xml_sem_gc < GC_A_CADA

            @xml_sem_gc = 0
            GC.start(full_mark: false, immediate_sweep: true)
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

          # #3540 — o arquivo maior que o teto, lido até ele: o que ficou de fora vai ao aviso ao dono pelo mesmo caminho das
          # páginas do PDF (Source#paginas_de_fora, gravado pelo mark_ready! → Material::PaginasDeFora → o cartão "Li X de
          # N"), com a unidade do formato. `lidas`/`total` só quando o formato as conta de verdade (o slide); o Word não tem
          # página no arquivo, e o aviso diz até onde leu (`ate`, o último trecho lido), que fica fora do log.
          # #3540 — o texto maior que MAX_CARACTERES para na última linha inteira antes do teto, e o cartão diz até onde leu.
          # Devolve o mesmo texto quando cabe (quem monta os blocos do arquivo inteiro sabe assim que não houve corte).
          def no_teto_de_caracteres(texto)
            return texto if texto.length <= MAX_CARACTERES

            corte = texto.rindex("\n", MAX_CARACTERES)
            # Sem quebra de linha antes do teto (ou só linhas em branco), corta no próprio teto: o texto nunca volta vazio.
            corte = MAX_CARACTERES if corte.nil? || texto[0, corte].strip.empty?
            lido = texto[0, corte]
            ultima = lido[((lido.rstrip.rindex("\n") || -1) + 1)..].to_s.strip
            registrar_parte_lida('parte', ate: ultima.gsub(' | ', ', ').truncate(MAX_DO_ATE, separator: ' '))
            lido
          end

          def registrar_parte_lida(unidade, lidas: nil, total: nil, ate: nil)
            fora = { 'unidade' => unidade }
            fora = fora.merge('texto_alem_do_teto' => total - lidas, 'paginas_total' => total) if total
            fora = fora.merge('ate' => ate) if ate.present?
            # O anexo do Guia e o ensaio do agente do post não são um Source e não têm id.
            id = @source.id if @source.respond_to?(:id)
            Rails.logger.warn("[autonomia] arquivo_lido_em_parte #{fora.except('ate').merge('source_id' => id).to_json}")
            @source.paginas_de_fora = fora if @source.respond_to?(:paginas_de_fora=)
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
            # #3540 — o anexo vai ao disco em pedaços (o download com bloco), sem passar inteiro pela memória do worker.
            bytes ? file.write(bytes) : @source.file.download { |pedaco| file.write(pedaco) }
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
