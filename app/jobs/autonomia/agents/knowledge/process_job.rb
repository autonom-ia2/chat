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

        def perform(source_id, token, tentativa = 1)
          source = Autonomia::Agents::Source.for_kept_agents.find_by(id: source_id)
          return if source.blank? || !active?(source, token)

          count = Ingestor.new(source: source, token: token).perform
          # #1426 (t4e) — material grande: o índice por seção ainda na leitura, gravado pelo mark_ready! com o "pronto".
          ResumoPorSecao.new(source: source, token: token).resumir!
          source.mark_ready!(token, chunk_count: count)
          revisar(source, token)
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
          falhar(source, token, e.message, tentativa)
        rescue StandardError => e
          Rails.logger.error("[Autonomia::Agents::Knowledge::ProcessJob] source=#{source_id} #{e.class}: #{e.message}")
          falhar(source, token, 'ingestion_error', tentativa)
        end

        private

        # Revisor v2: avalia a fonte recém-ingerida (nota/confiança/resumo) e recomputa o MAPA DE
        # TEMAS + confiança geral. Guardados pelo mesmo token (anti-supersede) e best-effort: o
        # Reviewer faz rescue interno → nunca derruba a ingestão que já gravou o conhecimento.
        def revisar(source, token)
          Reviewer.new(source: source, token: token).review_source!
          # #2487: o material só de um post ou anúncio não mexe na base do agente (mapa de temas, instrução, conferências).
          Reviewer.recompute_overall!(source.agent) if source.care_id.nil?
        end

        def active?(source, token)
          source.processing? && source.sync_token == token
        end

        # A fonte continua `processing` com o mesmo token: uma releitura pedida no meio-tempo troca o token, e a tentativa
        # agendada vira no-op (active?).
        def falhar(source, token, message, tentativa)
          espera = ESPERAS[tentativa - 1]
          return mark_failed(source, token, message) unless tentar_de_novo?(source, message, espera)

          source.anotar_tentativa!(tentativa + 1)
          self.class.set(wait: espera).perform_later(source.id, token, tentativa + 1)
        end

        def tentar_de_novo?(source, message, espera)
          source.present? && espera.present? && Autonomia::Agents::Material::Motivo.passageiro?(message, source.source_type)
        end

        def mark_failed(source, token, message)
          return if source.blank?

          source.mark_failed!(token, message)
        end

        def handle_empty_extraction(source, token, message)
          return if source.blank?

          if Autonomia::Agents::KnowledgeEntry.where(source_id: source.id).exists?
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
