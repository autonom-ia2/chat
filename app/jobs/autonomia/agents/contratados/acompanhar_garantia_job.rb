# Uma passada do acompanhamento de uma garantia emitida (#3967): a emissão sem confirmação, a apólice e os boletos
# (`SeguroGarantia::Acompanhamento`). Quem enfileira é a ferramenta de emitir, um minuto depois, e a varredura
# (`VarreduraDaGarantiaJob`), que também é a nova tentativa.
class Autonomia::Agents::Contratados::AcompanharGarantiaJob < ApplicationJob
  queue_as :low
  sidekiq_options retry: false

  PRIMEIRA_PASSADA = 1.minute

  # A garantia já foi emitida: a fila fora do ar não pode virar erro para quem chamou. A varredura cobre.
  def self.depois_de_emitir(cotacao)
    emissao = ::Autonomia::Agents::EmissaoDeGarantia.find_by(account_id: cotacao.account_id, chave_da_garantia: cotacao.chave_da_garantia)
    set(wait: PRIMEIRA_PASSADA).perform_later(emissao.id) if emissao
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguro_garantia] acompanhamento_nao_agendado cotacao=#{cotacao.id} #{e.class}")
  end

  def perform(emissao_id)
    emissao = ::Autonomia::Agents::EmissaoDeGarantia.find_by(id: emissao_id)
    return if emissao.nil? || !::Autonomia::Agents::Config.enabled?(emissao.account)

    ::Autonomia::Agents::Tools::Native::SeguroGarantia::Acompanhamento.new(emissao).conferir
  end
end
