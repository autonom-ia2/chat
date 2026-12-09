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
          return ProcessJob.perform_later(source.id, source.begin_ingestion!) if token_da_falha.nil?

          token = releitura_sozinha(source, token_da_falha)
          ProcessJob.perform_later(source.id, token, 1, ProcessJob::ULTIMA_RODADA) if token
        end

        private

        # A conferência e o começo da leitura na mesma trava da linha (relida do banco): um "Ler de novo" da pessoa no mesmo
        # instante ou já trocou o token (esta não acontece) ou espera esta começar e a substitui. Nunca o contrário.
        def releitura_sozinha(source, token_da_falha)
          source.with_lock { source.begin_ingestion! if nova_leitura_vale?(source, token_da_falha) }
        end

        def nova_leitura_vale?(source, token)
          source.failed? && source.sync_token == token && !mandado_de_novo?(source)
        end

        def mandado_de_novo?(source)
          source.agent.sources.where(reference: source.reference, care_id: source.care_id).exists?(['id > ?', source.id])
        end
      end
    end
  end
end
