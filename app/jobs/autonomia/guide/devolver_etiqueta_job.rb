# A etiqueta que o desfazer do Guia trouxe de volta, posta de novo em quem a usava (`EtiquetaApagada`, #4085).
class Autonomia::Guide::DevolverEtiquetaJob < ApplicationJob
  queue_as :default

  def perform(account_id, mudanca_id)
    account = ::Account.find_by(id: account_id)
    mudanca = ::Autonomia::Guide::Mudanca.find_by(id: mudanca_id)
    ::Autonomia::Guide::EtiquetaApagada.new(account, mudanca).devolver if account && mudanca
  end
end
