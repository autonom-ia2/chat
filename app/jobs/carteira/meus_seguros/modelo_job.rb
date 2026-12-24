# Pede à Meta o modelo do link de "Meus seguros" (#4145), fora da requisição. O Garantir confere a autorização do dono, não
# duplica pelo nome e não recria o que está em análise: repetir é seguro.
class Carteira::MeusSeguros::ModeloJob < ApplicationJob
  class MetaFora < StandardError; end

  queue_as :low
  retry_on(MetaFora, wait: 5.minutes, attempts: 3) { |_job, erro| ChatwootExceptionTracker.new(erro).capture_exception }
  discard_on ActiveRecord::RecordNotFound

  def perform(inbox_id)
    inbox = Inbox.find(inbox_id)
    resultado = Whatsapp::Templates::Garantir.call(inbox: inbox, finalidade: Carteira::MeusSeguros::Modelo::FINALIDADE)
    Rails.logger.info("[carteira][meus_seguros][modelo] inbox_id=#{inbox.id} status=#{resultado[:status]} motivo=#{resultado[:motivo] || '-'}")
    raise MetaFora, "inbox_id=#{inbox.id}" if resultado[:motivo] == 'meta_fora'
  end
end
