module Autonomia
  module Agents
    module Knowledge
      # Submete a ingestão de uma fonte: marca processing + gera o sync_token (begin_ingestion!) e
      # delega o trabalho pesado (extração+embedding) ao ProcessJob. Separação submeter->processar
      # idêntica ao padrão Submit/Poll da Fase C. Re-sync = novo IngestJob (novo token supersede o
      # anterior; jobs velhos viram no-op pelo token-guard).
      class IngestJob < ApplicationJob
        queue_as :medium

        # #3532 — `token_da_falha`: a nova leitura que o ProcessJob agenda sozinho depois de uma falha passageira. É a última
        # rodada, e só lê se o material continua falho daquela leitura: tirado (apagado), relido (outro token) ou mandado de
        # novo (outro material com o mesmo nome ou endereço) no meio-tempo, ela não acontece.
        def perform(source_id, token_da_falha = nil)
          source = Autonomia::Agents::Source.for_kept_agents.find_by(id: source_id)
          return if source.blank?
          return if token_da_falha && !nova_leitura_vale?(source, token_da_falha)

          token = source.begin_ingestion!
          token_da_falha ? ProcessJob.perform_later(source.id, token, 1, ProcessJob::ULTIMA_RODADA) : ProcessJob.perform_later(source.id, token)
        end

        private

        def nova_leitura_vale?(source, token)
          source.failed? && source.sync_token == token && !mandado_de_novo?(source)
        end

        def mandado_de_novo?(source)
          source.agent.sources.where(reference: source.reference, care_id: source.care_id).where('id > ?', source.id).exists?
        end
      end
    end
  end
end
