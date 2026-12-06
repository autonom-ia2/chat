# #3419 — o evento `session.status` do motor (Webhooks::WahaStatusController) aplicado às caixas WAHA comuns daquela sessão. Uma sessão
# pode ter caixas duplicadas de antes do #2478 (Waha::Conexoes::MesmaSessao): todas caem juntas. A sessão que não é de caixa comum
# (a do WhatsApp Híbrido, por exemplo) não acha caixa e fica de fora.
class Waha::Conexoes::EstadoDaSessaoJob < ApplicationJob
  queue_as :high
  # O primeiro argumento é a sessão, que é o número da caixa: não vai para o log do enfileiramento.
  self.log_arguments = false

  def perform(sessao, status, motivo, recebido_em)
    Inbox.where(channel: Channel::Api.where("additional_attributes ->> 'provider' = 'waha'")
                                     .where("additional_attributes ->> 'session' = ?", sessao)).find_each do |inbox|
      Waha::Conexoes::EstadoDaSessao.new(inbox).aplicar!(status, motivo, recebido_em: Time.zone.at(recebido_em))
    end
  end
end
