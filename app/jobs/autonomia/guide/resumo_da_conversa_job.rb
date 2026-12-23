# Resume o começo de uma conversa comprida com o Guia, depois da resposta (#4082). Falhou, a pergunta seguinte agenda outra.
class Autonomia::Guide::ResumoDaConversaJob < ApplicationJob
  queue_as :low

  # Só a classe do erro: a mensagem pode trazer o texto da conversa.
  discard_on StandardError do |job, error|
    Rails.logger.error("[autonomia][guide][resumo_da_conversa] conversa=#{job.arguments.first} #{error.class}")
  end

  def perform(conversa_id)
    conversa = ::Autonomia::Guide::Conversa.find_by(id: conversa_id)
    ::Autonomia::Guide::ResumoDaConversa.new(conversa).atualizar! if conversa
  end
end
