module Autonomia
  module Guide
    # Prepara o manual do Guia de uma conta. Falhou, tenta de novo sozinho; se nenhuma das tentativas der certo, avisa a
    # equipe em até 10 minutos (#4082, termo 1.6). A pessoa não espera por ele: o Guia responde com o manual anterior ou
    # prepara o primeiro na própria pergunta (`Chat#preparar_agora`).
    class EnsureJob < ApplicationJob
      queue_as :medium

      # Quatro tentativas em cerca de 5 minutos, com folga para o tempo de cada uma.
      retry_on StandardError, wait: 90.seconds, attempts: 4 do |job, erro|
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
        motivo = ::Autonomia::Guide::MotivoDaIa.do_erro(erro)
        Rails.logger.error("[autonomia][guide][ensure_job] account=#{conta&.id} desistiu #{motivo || erro.class}")
        ::ChatwootExceptionTracker.new(erro, account: conta).capture_exception if motivo.nil?
      end
    end
  end
end
