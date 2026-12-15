# #1941 — Prepend em Webhooks::Trigger. Quando o webhook da caixa API falha, o Chatwoot marca a mensagem do evento como
# `failed` ("Falha ao enviar"), seja ela qual for. Mas o webhook leva ao conector também a mensagem que o cliente
# mandou, o eco do que saiu pelo celular (`external_echo`) e a nota interna, e nenhuma delas depende dele para existir:
# o cliente via "Falha ao enviar" em mensagem recebida (6.144 em conversas abertas, na queda do conector de 16/10).
# Aqui só fica `failed` o que o chat2you manda ao cliente por esse webhook e que ainda não chegou: entregue ou lida já
# está no celular do cliente, e um `message_updated` depois (recibo, edição) que falhe não desfaz isso. O resto da
# falha segue igual (log).
# Na caixa WAHA, a atualização que o conector não lê (o player do áudio, a transcrição) também não diz nada do envio: sem isto,
# ela marcaria `failed` a mensagem que ainda está sendo tentada de novo (Waha::NovaTentativa, #3924).
module Webhooks::FalhaSoNoQueSai
  private

  def update_message_status(error)
    return unless sai_pelo_webhook?(message) && pede_envio?(message)

    super
  end

  def pede_envio?(message)
    !message.inbox.channel.try(:waha_provider?) || Waha::OperacaoInterna.evento_lido?(@payload.to_h.with_indifferent_access)
  end

  def sai_pelo_webhook?(message)
    (message.outgoing? || message.template?) && !message.private? && !message.delivered? && !message.read? &&
      message.content_attributes.to_h['external_echo'].blank?
  end
end
