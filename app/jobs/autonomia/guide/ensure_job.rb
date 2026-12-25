module Autonomia
  module Guide
    # Prepara o manual do Guia de uma conta. Falhou, tenta de novo sozinho; se nenhuma das tentativas der certo, avisa a
    # equipe em até 10 minutos (#4082, termo 1.6). A pessoa não espera por ele: o Guia responde com o manual anterior
    # ou, na conta sem nenhum, com a lista de explicações, a conta e a internet (`Seed#ready_agent`).
    class EnsureJob < ApplicationJob
      queue_as :medium

      # Cabem em 10 minutos mesmo com a OpenAI lenta em todos os lotes (`ManualGravado::PRAZO_DO_LOTE`).
      TENTATIVAS = 4
      ESPERA = 1.minute
      retry_on StandardError, wait: ESPERA, attempts: TENTATIVAS do |job, erro|
        job.send(:avisar, erro)
      end

      def perform(account_id)
        account = ::Account.find_by(id: account_id)
        return if account.blank?

        agent = ::Autonomia::Guide::Seed.preparar!(account)
        Rails.logger.info("[autonomia][guide][ensure_job] account=#{account.id} agent=#{agent&.id} ready=#{agent.present?}")
      end

      private

      # Sem crédito ou com a chave recusada, quem resolve é a conta, e o Guia diz isso na pergunta: só o log.
      def avisar(erro)
        conta = ::Account.find_by(id: arguments.first)
        motivo = conta && ::Autonomia::Guide::MotivoDaIa.do_preparo(erro, conta)
        Rails.logger.error("[autonomia][guide][ensure_job] account=#{conta&.id} desistiu #{motivo || erro.class}")
        ::ChatwootExceptionTracker.new(erro, account: conta).capture_exception if motivo.nil?
      end
    end
  end
end
