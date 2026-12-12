module Autonomia
  module Agents
    module Knowledge
      # Processa a ingestão de uma fonte de forma síncrona (embeddings são chamadas curtas — não há
      # background OpenAI aqui, logo não há poll). Idempotente via token-guard: só age se a fonte
      # ainda estiver processing E o sync_token for o desta execução; toda escrita posterior
      # (mark_ready!/mark_failed!) só vence se o token continuar ativo (anti-supersede).
      class ProcessJob < ApplicationJob
        queue_as :medium

        # #3532 — falha passageira (site fora do ar, erro nosso) é tentada de novo antes de pedir algo à pessoa: até 3
        # leituras, com estas esperas entre elas. A soma fica bem abaixo do teto da releitura (Source::TETO_DA_RELEITURA),
        # para o material não parecer parado enquanto espera.
        ESPERAS = [30.seconds, 2.minutes].freeze
        # Esgotadas as tentativas, a falha passageira ganha mais uma rodada, sozinha, depois desta espera (IngestJob). A tela
        # diz quando (Source::NOVA_LEITURA_EM). Na última rodada, a falha fica com a pessoa.
        NOVA_LEITURA = 1.hour
        ULTIMA_RODADA = 2
        # #3540 — a espera na fila quando as leituras de arquivo estão todas ocupadas (LeituraPesada).
        NA_FILA = 20.seconds

        def perform(source_id, token, tentativa = 1, rodada = 1)
          source = Autonomia::Agents::Source.for_kept_agents.find_by(id: source_id)
          return if source.blank? || !active?(source, token)

          count = LeituraPesada.na_vaga(source) { Ingestor.new(source: source, token: token).perform }
          return esperar_vaga(source, token, tentativa, rodada) if count == LeituraPesada::SEM_VAGA

          concluir(source, token, count)
        rescue Ingestor::Superseded
          # Outra ingestão (re-sync) venceu o token enquanto extraíamos: este job vira no-op e NÃO
          # toca o conhecimento (que já pertence à geração nova). Nada a marcar.
          Rails.logger.info("[autonomia] leitura_superada source=#{source_id}")
        rescue Ingestor::EmptyExtraction => e
          # Re-sync extraiu vazio: se a fonte JÁ tinha conhecimento bom, PRESERVA a geração anterior
          # (não apaga, restaura o estado/recuperabilidade); só marca failed se nunca houve entries.
          handle_empty_extraction(source, token, e.message)
        rescue Processors::Base::UnsupportedFormat => e
          mark_failed(source, token, "unsupported_format: #{e.message}")
        rescue Processors::Base::ExtractionError,
               Autonomia::Agents::EmbeddingService::EmbeddingError => e
          falhar(source, token, e, tentativa, rodada)
        rescue StandardError => e
          # Bug ou configuração (chave de IA, anexo sumido): repetir não conserta e gastaria leitura paga.
          Rails.logger.error("[Autonomia::Agents::Knowledge::ProcessJob] source=#{source_id} #{e.class}: #{e.message}")
          mark_failed(source, token, 'ingestion_error')
        end

        private

        def concluir(source, token, count)
          # #1426 (t4e) — material grande: o índice por seção ainda na leitura, gravado pelo mark_ready! com o "pronto".
          ResumoPorSecao.new(source: source, token: token).resumir!
          source.mark_ready!(token, chunk_count: count)
          revisar(source, token)
          agendar_nova_tentativa_do_site(source, token)
        end

        # Revisor v2: avalia a fonte recém-ingerida (nota/confiança/resumo) e recomputa o MAPA DE
        # TEMAS + confiança geral. Guardados pelo mesmo token (anti-supersede) e best-effort: o
        # Reviewer faz rescue interno → nunca derruba a ingestão que já gravou o conhecimento.
        def revisar(source, token)
          Reviewer.new(source: source, token: token).review_source!
          # #2487: o material só de um post ou anúncio não mexe na base do agente (mapa de temas, instrução, conferências).
          Reviewer.recompute_overall!(source.agent) if source.care_id.nil?
          agendar_nova_conferencia(source, token)
        end

        # #3532 — a IA estava fora e a revisão terminou sem parecer: o sistema confere de novo sozinho, uma vez, na mesma hora
        # da nova leitura. A nova conferência (ConferirDeNovoJob) não passa por aqui, então não se repete. A Lia e os
        # contratados ficam como antes.
        # O PDF lido por OCR fica de fora: a origem da leitura (Source#leitura_de_imagem) só existe nesta leitura, e uma
        # hora depois o Revisor o conferiria como "camada de texto". Fica com o passo na tela ("Ler de novo").
        def agendar_nova_conferencia(source, token)
          return if source.agent.instrucao_mantida? || source.leitura_de_imagem
          return unless Autonomia::Agents::Material::Motivo.de(source.reload) == 'revisao_incompleta'

          quando = NOVA_LEITURA.from_now
          ConferirDeNovoJob.set(wait_until: quando).perform_later(source.id, token) if source.anotar_nova_conferencia!(token, quando)
        end

        # #3543 — as páginas do site que não abriram são tentadas de novo sozinhas, na hora que a leitura marcou (o Retry-After
        # do site, ou uma hora depois).
        def agendar_nova_tentativa_do_site(source, token)
          quando = Time.zone.parse(source.site.to_h['nova_tentativa_em'].to_s)
          NovaTentativaDoSiteJob.set(wait_until: quando).perform_later(source.id, token) if quando
        end

        # #3540 — sem vaga para ler o arquivo: volta para a fila sem gastar tentativa. A anotação renova o "Lendo…" da tela
        # (Source#lendo_agora?), para o material na fila não parecer parado.
        def esperar_vaga(source, token, tentativa, rodada)
          source.anotar_na_fila!
          self.class.set(wait: NA_FILA).perform_later(source.id, token, tentativa, rodada)
        end

        def active?(source, token)
          source.processing? && source.sync_token == token
        end

        # A fonte continua `processing` com o mesmo token: uma releitura pedida no meio-tempo troca o token, e a tentativa
        # agendada vira no-op (active?).
        def falhar(source, token, erro, tentativa, rodada)
          return mark_failed(source, token, erro.message) unless passageira?(source, erro)

          espera = ESPERAS[tentativa - 1]
          return tentar_de_novo(source, token, tentativa, rodada, espera) if espera

          mark_failed(source, token, erro.message)
          agendar_nova_leitura(source, token) if rodada < ULTIMA_RODADA
        end

        # Passageira pela classe do erro: o provedor de embeddings fora, lento ou no limite (EmbeddingService::Passageira) ou
        # o site que não respondeu. Chave errada, cota e bug não passam sozinhos e vão direto para a pessoa.
        def passageira?(source, erro)
          return false unless tenta_sozinho?(source)
          return true if erro.is_a?(Autonomia::Agents::EmbeddingService::Passageira)

          erro.is_a?(Processors::Base::ExtractionError) &&
            Autonomia::Agents::Material::Motivo.passageiro?(erro.message, source.source_type)
        end

        # A Lia e os contratados ficam como antes (decisão do #3532). Material já aceito também: o mark_failed! devolve na
        # hora o parecer anterior e os trechos de antes seguem na busca, em vez de sumirem durante as tentativas.
        def tenta_sozinho?(source)
          return false if source.blank? || source.agent.instrucao_mantida?

          source.metadata.to_h.dig('prev_review', 'review_status') != 'accepted'
        end

        def tentar_de_novo(source, token, tentativa, rodada, espera)
          source.anotar_tentativa!(tentativa + 1)
          self.class.set(wait: espera).perform_later(source.id, token, tentativa + 1, rodada)
        end

        def agendar_nova_leitura(source, token)
          quando = NOVA_LEITURA.from_now
          IngestJob.set(wait_until: quando).perform_later(source.id, token) if source.anotar_nova_leitura!(token, quando)
        end

        def mark_failed(source, token, message)
          return if source.blank?

          source.mark_failed!(token, message)
        end

        def handle_empty_extraction(source, token, message)
          return if source.blank?

          # #3540 — só a geração servida (`ready`): o pendente de uma leitura interrompida no meio não é conhecimento.
          if Autonomia::Agents::KnowledgeEntry.ready.exists?(source_id: source.id)
            Rails.logger.warn(
              "[Autonomia::Agents::Knowledge::ProcessJob] empty re-ingest source=#{source.id} " \
              "(#{message}) — preserving previous generation, KB kept retrievable"
            )
            source.restore_previous_generation!(token)
          else
            mark_failed(source, token, message)
          end
        end
      end
    end
  end
end
