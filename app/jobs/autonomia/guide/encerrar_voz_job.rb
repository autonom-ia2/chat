# Encerra na OpenAI uma conversa por voz do Guia que já saiu do ar para a pessoa (#4086). Sem resposta da OpenAI em três
# tentativas, fecha a conta pelo relógio do servidor.
class Autonomia::Guide::EncerrarVozJob < ApplicationJob
  queue_as :default

  retry_on ::Autonomia::Guide::Voz::FimDaSessao::Falhou, wait: 10.seconds, attempts: 3 do |job, erro|
    sessao = ::Autonomia::Guide::SessaoDeVoz.find_by(id: job.arguments.first)
    Rails.logger.warn("[guia][voz] sessao=#{job.arguments.first} fechada pelo relogio: #{erro.message}")
    ::Autonomia::Guide::Voz::Encerramento.new(sessao).desistir if sessao
  end

  def perform(sessao_id)
    sessao = ::Autonomia::Guide::SessaoDeVoz.find_by(id: sessao_id)
    ::Autonomia::Guide::Voz::Encerramento.new(sessao).perform if sessao
  end
end
