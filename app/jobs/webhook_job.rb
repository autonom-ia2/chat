class WebhookJob < ApplicationJob
  queue_as :medium

  # Só a resposta ao cliente numa caixa WAHA levanta este erro por aqui (Waha::NovaTentativa, #3924).
  retry_on Webhooks::Trigger::RetryableError, wait: ->(execucoes) { Waha::NovaTentativa.espera(execucoes) },
                                              attempts: Waha::NovaTentativa::EXECUCOES do |job, error|
    Waha::NovaTentativa.desistir(job.arguments.second, error)
  end

  #  There are 3 types of webhooks, account, inbox and agent_bot
  def perform(url, payload, webhook_type = :account_webhook, secret: nil, delivery_id: nil)
    return if executions > 1 && !Waha::NovaTentativa.seguir?(url, payload, webhook_type, secret: secret, delivery_id: delivery_id)

    Webhooks::Trigger.execute(url, payload, webhook_type, secret: secret, delivery_id: delivery_id)
  end
end
