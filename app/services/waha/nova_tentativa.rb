# #3924 — A resposta ao cliente numa caixa WAHA que não chegou ao conector por falha passageira (motor trocando ou reiniciando)
# não vira "não enviada" na hora: o WebhookJob tenta de novo, 4 vezes em ~2 min (tempo aprovado pelo Rodrigo em 15/12/2026), e
# só depois da última marca a falha.
# - Falha passageira: rede (sem conexão, sem resposta no prazo), 5xx e 404. O 404 entra porque é o que o Traefik na frente do motor
#   responde quando está sem rota para ele (16/10): nada chegou ao conector. As outras recusas (4xx) falham na hora.
# - Sem duplicar: o conector guarda cada parte que enviou, pela conversa e pelo id da mensagem, e pula a que já saiu, com uma trava
#   por conversa. Por isso só as caixas WAHA: numa caixa de API de outro sistema não dá para saber se a segunda entrega repete.
# - Operação interna do conector fica de fora: a autorização dela vale para um envio só (Waha::OperacaoInterna).
# - Na última falha, a mensagem fica como a que o conector avisa que não saiu (Waha::NotaDeEnvio): texto simples, e sem pedir outro
#   envio ao conector. Ela só sai de novo no "Enviar de novo".
# - Editada enquanto esperava: vai o texto de agora, num pedido novo, que passa de novo pela Waha::VerificacaoDeOrigem.
# A ordem entre mensagens da conversa não é garantida: a seguinte pode sair enquanto esta espera.
module Waha::NovaTentativa
  CAIXA = 'api_inbox_webhook'.freeze
  ESPERAS = [5.seconds, 20.seconds, 45.seconds, 60.seconds].freeze
  EXECUCOES = ESPERAS.size + 1
  SEM_ROTA = 404

  module_function

  def espera(execucoes)
    ESPERAS.fetch(execucoes - 1, ESPERAS.last)
  end

  def cabe?(payload, webhook_type, error)
    return false unless webhook_type.to_s == CAIXA && passageira?(error)

    dados = payload.to_h.with_indifferent_access
    return false if !Waha::OperacaoInterna.evento_lido?(dados) || Waha::OperacaoInterna.operacao?(dados)

    message = Message.find_by(id: dados[:id])
    message.present? && message.inbox.channel.try(:waha_provider?) && pendente?(message)
  end

  # Antes de cada nova tentativa. Apagada, já entregue ou já não enviada enquanto esperava: não há o que mandar.
  def seguir?(url, payload, webhook_type, **)
    return true unless webhook_type.to_s == CAIXA

    dados = payload.to_h.with_indifferent_access
    message = Message.find_by(id: dados[:id])
    return false unless message && pendente?(message)
    return true if edicao(dados[:content_attributes]) == edicao(message.content_attributes)

    WebhookJob.perform_later(url, com_texto_atual(message, dados), webhook_type, **)
    false
  end

  def desistir(payload, error)
    message = Message.find_by(id: payload.to_h.with_indifferent_access[:id])
    return unless message && pendente?(message)

    Rails.logger.warn("[waha][nova_tentativa] não enviada message=#{message.id} inbox=#{message.inbox_id} status=#{error.status.inspect}")
    Waha::NotaDeEnvio.marcar_nao_enviada(message, Waha::NotaDeEnvio.texto(message.account, :outro))
  end

  # Nossa, para o cliente, e ainda não chegou nem falhou.
  def pendente?(message)
    return false if message.incoming? || message.private? || message.content_attributes.to_h['external_echo']

    message.sent? && message.deleted.blank?
  end

  def edicao(atributos)
    atributos.to_h.with_indifferent_access[Waha::RichNative::Edits::EDITED_AT_KEY]
  end

  def com_texto_atual(message, dados)
    payload = message.webhook_data.merge(event: dados[:event])
    return payload unless dados[:content_attributes].to_h.key?('waha_text')

    texto = Waha::RichNative::OutgoingHints.whatsapp_text(message.content, message)
    payload.merge(content_attributes: payload[:content_attributes].to_h.merge('waha_text' => texto))
  end

  def passageira?(error)
    # O endereço do motor que não resolve (DNS fora) chega como endereço inseguro.
    return true if error.is_a?(SafeFetch::FetchError) || error.cause.is_a?(SsrfFilter::UnresolvedHostname) || error.cause.is_a?(Resolv::ResolvError)

    error.is_a?(SafeFetch::HttpError) && (error.status.to_i >= 500 || error.status.to_i == SEM_ROTA)
  end
end
