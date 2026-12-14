# D11 (#3793): o lembrete diário de que o segredo da chave da Microsoft vai vencer.
class EmailOauth::AvisoDeVencimentoJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    EmailOauth::AvisoDeVencimento.new.call
  end
end
