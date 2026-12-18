# Uma passada do lembrete de vencimento de uma garantia emitida (#3991, `SeguroGarantia::LembreteDeVencimento`). Quem enfileira é a
# varredura diária (`VarreduraDosVencimentosJob`) e o próprio lembrete, que confere no canal pouco depois de mandar.
class Autonomia::Agents::Contratados::LembrarVencimentoJob < ApplicationJob
  queue_as :low
  sidekiq_options retry: false

  CONFERIR_EM = 15.minutes

  # A mensagem já está na conversa: a fila fora do ar não pode virar erro. A varredura de amanhã confere.
  def self.conferir_depois(emissao)
    set(wait: CONFERIR_EM).perform_later(emissao.id)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguro_garantia] lembrete_nao_conferido emissao=#{emissao.id} #{e.class}")
  end

  def perform(emissao_id)
    emissao = ::Autonomia::Agents::EmissaoDeGarantia.find_by(id: emissao_id)
    return if emissao.nil?

    ::Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento.new(emissao).lembrar
  end
end
