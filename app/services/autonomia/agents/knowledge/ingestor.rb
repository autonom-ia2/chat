module Autonomia
  module Agents
    module Knowledge
      # Orquestrador síncrono da ingestão de UMA fonte (rodado dentro do ProcessJob):
      # extrai texto -> chunka -> embeda e grava em lotes (`pending`) -> troca o conhecimento antigo da fonte pelos
      # KnowledgeEntry novos (content + embedding + chunk_index, status: ready). Retorna a contagem
      # de chunks gravados; qualquer erro sobe p/ o job marcar a fonte como `failed`.
      class Ingestor
        # Levantada quando, na hora de gravar, outra ingestão (re-sync) já venceu o sync_token: o job
        # antigo NÃO pode tocar o conhecimento da geração nova.
        class Superseded < StandardError; end
        # Extração/embeddings vazios: NÃO é falha comum — o ProcessJob preserva a geração anterior
        # (não apaga, não rebaixa) em vez de marcar failed e perder o KB bom da recuperação.
        class EmptyExtraction < StandardError; end

        # #3540 — o máximo de trechos de um material. Com a gravação em lotes (LOTE), os vetores não ficam mais todos na memória,
        # e o teto passou de 6 mil para 50 mil (PR 3): uma tabela de 1000 páginas com 40 fileiras por página (o PDF mais denso
        # que o teto de páginas deixa ler) dá 42 mil trechos, e entra inteira. Medido no M4 nessa tabela: 440 MB de pico em
        # lotes, contra 970 MB guardando os vetores (o que o teto de 6 mil evitava). O teto fica pelo banco e pelo embedding
        # pago por trecho: cada trecho ocupa ~9 KB na tabela (50 mil, ~450 MB) e o pior caso custa ~US$ 0,50 no
        # text-embedding-3-small. Zero regressão: o que vem até a página MAX_PAGINAS_DE_ANTES (o teto de páginas de antes)
        # nunca sai. O teto corta só o que passa disso, e o cartão das páginas de fora avisa quando o texto de alguma página
        # saiu. Só onde há o teto de páginas (Fase 2, fora da Lia), como ele.
        MAX_TRECHOS = 50_000
        MAX_PAGINAS_DE_ANTES = 300
        ITEM = 'item'.freeze
        # #3540 (PR 3) — a leitura é gravada em lotes: cada lote é embedado e gravado `pending` (fora da busca, que só lê
        # `ready`), e os vetores dele saem da memória antes do próximo. Antes, os vetores do material inteiro ficavam na
        # memória até o fim (~12 KB por trecho no text-embedding-3-small). No fim, numa transação curta, a geração anterior
        # sai e a nova vira `ready`, de uma vez. A falha no meio apaga os pendentes desta leitura, e a geração anterior fica
        # como estava, como antes. 480 são 5 chamadas cheias da API (EmbeddingService::EMBED_BATCH_SIZE, 96).
        LOTE = 480
        # A execução dona do trecho pendente, no metadata, até a promoção: duas leituras da mesma fonte (a releitura pedida no
        # meio de outra, ou o mesmo job entregue duas vezes, com o mesmo token) gravam pendentes ao mesmo tempo, e cada uma só
        # promove ou apaga os seus.
        LEITURA = 'leitura'.freeze

        def initialize(source:, token:)
          @source = source
          @token = token
          @agent = source.agent
          @account = source.account
          # Resolve o modelo/coluna UMA vez por ingestão: embed e write usam o MESMO modelo, mesmo se a
          # config global virar no meio (coerência dimensão↔coluna). Backfill pode injetar override aqui.
          @model = Config.active_embedding_model
          @leitura = SecureRandom.hex(8)
        end

        def perform
          @processor = Processors::Dispatcher.for(@source)
          text = @processor.extract
          # #3541 — o formato lido: o do arquivo a que um link levou, ou o da própria fonte.
          @tipo_lido = @processor.tipo_lido
          # B2.1/B2.2 — chunker ADAPTATIVO (janela por tipo/estilo via source_type + assinatura) já
          # devolvendo a metadata determinística por chunk (heading/material_type/keywords/char_span).
          entries = trechos_que_cabem(trechos(text))
          # DATA-LOSS GUARD: extração vazia (PDF escaneado, página em branco, só espaços, tudo abaixo
          # do MIN_CHUNK) NÃO pode trocar a geração por nada — isso apagaria o conhecimento bom
          # anterior num re-sync ruim/transitório. Levanta ANTES de qualquer delete → o job marca a
          # fonte como `failed` e os KnowledgeEntry antigos ficam INTACTOS.
          raise EmptyExtraction, vazio if entries.empty?

          # B2.3 — UMA classificação de IA por fonte (topics/entities/doc_style), carimbada em TODO
          # chunk. Best-effort: nunca derruba a ingestão (degrada p/ vazio).
          @doc_classification = DocumentClassifier.new(source: @source, text: text).classify

          gravar_em_lotes(entries)
        end

        private

        # #3541 — o link que levou a um arquivo diz qual (empty_extraction: pdf): a tela não fala de "site sem texto" para um
        # PDF escaneado. O prefixo é o mesmo (Material::Motivo).
        def vazio
          @tipo_lido == @source.source_type ? 'empty_extraction' : "empty_extraction: #{@tipo_lido}"
        end

        # #1426 (t4e) — PDF grande em seções (Source#secoes, posto pelo processador): cada seção é cortada à parte e os
        # trechos levam as páginas dela (o `char_span` de cada trecho continua sendo o tamanho dele). Sem seções, o texto
        # inteiro vai ao Chunker, como antes.
        def trechos(text)
          por_secao = trechos_por_secao_que_cabem(text)
          return por_secao if por_secao

          secoes = @source.respond_to?(:secoes) ? @source.secoes : nil
          return Chunker.new(text, source_type: @tipo_lido).chunks_with_metadata if secoes.blank?

          secoes.flat_map do |secao|
            Chunker.new(secao['texto'], source_type: @tipo_lido).chunks_with_metadata
                   .map { |entry| entry.merge(paginas: secao['paginas']) }
          end
        end

        def trechos_que_cabem(entries)
          return entries if entries.size <= MAX_TRECHOS || !com_teto?

          # O corte é um começo da lista (o trecho de item aponta pelo índice o trecho da seção, que vem antes dele). Fica tudo
          # até o último trecho da página de antes: a seção que passa dela põe os trechos dela antes dos itens, e o item da
          # página 300 vem depois do trecho da 301. Sem página (o material que não é PDF), tudo fica.
          ultimo = entries.rindex { |entry| paginas_do(entry).first.to_i <= MAX_PAGINAS_DE_ANTES }
          ate = [MAX_TRECHOS, ultimo.to_i + 1].max
          return entries if ate >= entries.size

          ficam = entries.first(ate)
          anotar_trechos_de_fora(entries.drop(ate))
          ficam
        end

        def paginas_do(entry)
          Array(entry[:paginas_do_trecho] || entry[:paginas]).map(&:to_i).select(&:positive?).minmax.compact
        end

        def com_teto?
          Autonomia::Agents::Fase2.ligada?(@account) && @agent&.instrucao_mantida? != true
        end

        # O que ficou de fora vai ao Source#paginas_de_fora, que o mark_ready! grava, só com página de que algum texto saiu:
        # o trecho de item serve só para achar, e o texto dele segue no trecho da seção. A página que perdeu só parte do texto
        # conta como de fora. A página que o OCR já contou (grande, prazo, falha) não conta de novo. Sem página de fora, só o
        # log: o texto todo entrou.
        def anotar_trechos_de_fora(saem)
          fora = (@source.paginas_de_fora || {}).dup
          sem_texto = paginas_sem_texto(saem, fora)
          medida = { source_id: @source.id, trechos_teto: MAX_TRECHOS, trechos_alem_do_teto: saem.size, paginas: sem_texto.size }
          Rails.logger.warn("[autonomia] trechos_de_fora #{medida.to_json}")
          return if sem_texto.empty? || !@source.respond_to?(:paginas_de_fora=)

          fora['paginas_total'] ||= @processor.paginas_total
          fora['texto_alem_do_teto'] = fora['texto_alem_do_teto'].to_i + sem_texto.size
          @source.paginas_de_fora = fora.merge('trechos_teto' => MAX_TRECHOS, 'trechos_alem_do_teto' => saem.size).compact
        end

        def paginas_sem_texto(saem, fora)
          contadas = Autonomia::Agents::Material::PaginasDeFora::LISTAS.values.flat_map { |chave| Array(fora[chave]) }
          paginas_de(saem.reject { |entry| entry.dig(:metadata, :material_type) == ITEM }) - contadas.map(&:to_i)
        end

        def paginas_de(entries)
          entries.each_with_object(Set.new) do |entry, paginas|
            primeira, ultima = paginas_do(entry)
            paginas.merge(primeira..(ultima || primeira)) if primeira
          end
        end

        # #1431 (F1) — o processor leu os blocos do formato: corte por seção, cada trecho com o caminho e as páginas dele
        # (`paginas_do_trecho`). No material grande, o trecho leva também a seção de 25 páginas onde começa (`paginas`),
        # como no corte de hoje: é por ela que o ResumoPorSecao agrupa e o Revisor reconhece o material grande.
        def trechos_por_secao(orcamento)
          secoes = @source.respond_to?(:secoes) ? Array(@source.secoes) : []
          CortePorSecao.new(@source.blocos, documento: documento, orcamento: orcamento).trechos.map do |trecho|
            faixa = trecho[:paginas] && secoes.find { |secao| Range.new(*secao['paginas']).cover?(trecho[:paginas].first) }&.dig('paginas')
            { text: trecho[:text], metadata: trecho[:metadata], paginas_do_trecho: trecho[:paginas], paginas: faixa }.compact
          end
        end

        # O nome do documento no começo do caminho de cada trecho: o do arquivo, sem a extensão. #3618 — a página de um site
        # (o link que não levou a um arquivo) leva o domínio: o nome do arquivo de "https://hub2you.ai/" seria "hub2you".
        def documento
          return File.basename(@source.reference.to_s, '.*').presence unless @tipo_lido == 'link'

          URI.parse(@source.external_link.presence || @source.reference.to_s).host.presence
        rescue URI::InvalidURIError
          nil
        end

        # #3536 — o corte por seção repete o caminho em cada trecho, o título da coluna em cada fileira, e a fileira de novo
        # como trecho de item; o arquivo que chega de fora não pode fazer disso mais que CortePorSecao::AMPLIACAO_MAXIMA vezes
        # o texto lido (memória do worker e embedding pago por trecho). O corte confere o orçamento trecho a trecho e para ali; o material
        # vai ao Chunker, como sem os blocos (nil), e o log diz quanto. Medido: uma tabela de preço com títulos de coluna
        # descritivos chega a ~11 vezes contando os itens; o piso deixa o material pequeno sempre no corte por seção.
        def trechos_por_secao_que_cabem(text)
          return unless @source.respond_to?(:blocos) && @source.blocos.present?

          trechos_por_secao(CortePorSecao.orcamento_para(text.to_s.length))
        rescue CortePorSecao::AcimaDoOrcamento => e
          medida = { source_id: @source.id, texto: text.to_s.length, motivo: e.message }
          Rails.logger.warn("[autonomia] corte_por_secao_acima_do_orcamento #{medida.to_json}")
          nil
        end

        # #1431 (PR 1b) — o vetor vazio é pulado sem renumerar: o chunk_index fica o índice da lista, que é para onde aponta o
        # `trecho_da_secao` do trecho de item. Antes de cada lote, a leitura confere que ainda é a vigente: a superada para
        # ali, sem pagar o embedding do resto. Extração com todos os vetores vazios não troca nada (EmptyExtraction).
        def gravar_em_lotes(entries)
          embedder = Autonomia::Agents::EmbeddingService.new(account: @account, model: @model)
          @gravados = 0
          algum_vetor = false
          entries.each_slice(LOTE).with_index do |lote, numero|
            raise Superseded unless vigente?

            vectors = embedder.embed_batch(lote.pluck(:text))
            algum_vetor ||= vectors.any?(&:present?)
            gravar_lote(lote, vectors, numero * LOTE)
          end
          raise EmptyExtraction, 'empty_embeddings' unless algum_vetor

          promover
        ensure
          pendentes.delete_all unless @promovida
        end

        def vigente?
          Source.exists?(id: @source.id, sync_token: @token, status: Source.statuses[:processing])
        end

        def gravar_lote(lote, vectors, inicio)
          KnowledgeEntry.transaction do
            lote.each_with_index do |entry, posicao|
              vector = vectors[posicao]
              next if vector.blank?

              create_entry(entry, vector, inicio + posicao)
              # O "N trechos" do material (chunk_count) conta o material, não os trechos de item (só para a busca).
              @gravados += 1 unless entry.dig(:metadata, :material_type) == ITEM
            end
          end
        end

        # Troca a geração (re-sync idempotente). Token-guard (padrão Fase C): trava a row da fonte e SÓ troca se o sync_token
        # desta execução ainda for o ativo E a fonte ainda estiver processing — senão `Superseded` (no-op), evitando que um
        # job velho apague o conhecimento de uma ingestão nova (race de resync). Sai tudo da fonte que não é pendente desta
        # leitura: a geração anterior e o pendente de uma leitura superada (ou interrompida no meio, num deploy). Retorna a
        # contagem gravada.
        def promover
          KnowledgeEntry.transaction do
            @source.lock!
            raise Superseded unless @source.sync_token == @token && @source.processing?

            KnowledgeEntry.where(source_id: @source.id)
                          .where("status <> ? OR metadata->>'#{LEITURA}' IS DISTINCT FROM ?", KnowledgeEntry.statuses[:pending], @leitura)
                          .delete_all
            # update_all: troca só o status e tira a marca da leitura, sem validação a rodar.
            pendentes.update_all(["status = ?, metadata = metadata - '#{LEITURA}', updated_at = ?", # rubocop:disable Rails/SkipsModelValidations
                                  KnowledgeEntry.statuses[:ready], Time.current])
          end
          @promovida = true
          @gravados
        end

        def pendentes
          KnowledgeEntry.pending.where(source_id: @source.id).where("metadata->>'#{LEITURA}' = ?", @leitura)
        end

        # B1 + B2 combinados. COLUNA do modelo ativo (B1): 3-small -> :embedding (a gem neighbor casta o
        # vetor); 3-large -> :embedding_large (halfvec 3072, escrito por SQL cru sanitizado — neighbor
        # 0.2.3 não conhece halfvec). METADATA rica (B2): source_type + heading/material_type/keywords/
        # char_span do chunk + doc (topics/entities/style) do classificador. `entry` é o hash
        # {text:, metadata:} do chunker adaptativo; `record` é a linha criada (p/ o write halfvec).
        def create_entry(entry, vector, index)
          record = KnowledgeEntry.create!(
            autonomia_agent_id: @agent.id, account_id: @account.id, source_id: @source.id,
            content: entry[:text], chunk_index: index, status: :pending,
            metadata: metadata_for(entry, index).merge(LEITURA => @leitura),
            **small_embedding_attr(vector)
          )
          write_large_embedding!(record, vector) if large_embedding?
        end

        def large_embedding?
          Config.embedding_column(@model) == Config::EMBEDDING_LARGE_COLUMN
        end

        def small_embedding_attr(vector)
          large_embedding? ? {} : { embedding: vector }
        end

        # halfvec via update_all sanitizado: o literal pgvector é "[v1,v2,...]" e o cast ::halfvec é
        # aplicado no SQL. Escopo por id (uma linha) — não toca a gem neighbor nem a coluna legada.
        def write_large_embedding!(record, vector)
          # update_all: escrita direta do halfvec (vetor recém-embedado, sem validação a rodar).
          KnowledgeEntry.where(id: record.id)
                        .update_all(['embedding_large = ?::halfvec', "[#{vector.join(',')}]"]) # rubocop:disable Rails/SkipsModelValidations
        end

        def metadata_for(entry, index)
          chunk_meta = entry[:metadata] || {}
          {
            source_type: @source.source_type,
            section_heading: chunk_meta[:section_heading],
            material_type: chunk_meta[:material_type],
            keywords: chunk_meta[:keywords] || [],
            char_span: chunk_meta[:char_span],
            chunk_index: index,
            doc: doc_metadata
          }.merge(entry.slice(:paginas, :paginas_do_trecho).compact)
            .merge(chunk_meta.slice(:caminho, :secao_id, :trecho_da_secao, :linhas, :endereco))
        end

        # Sub-hash da classificação do documento (B2.3), com chaves de string (jsonb) e à prova de nil.
        def doc_metadata
          cls = @doc_classification || DocumentClassifier::EMPTY
          { 'topics' => cls[:topics] || [], 'entities' => cls[:entities] || [], 'style' => cls[:doc_style] }
        end
      end
    end
  end
end
