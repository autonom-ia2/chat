# A linha da ligação que o conector da caixa WAHA grava na conversa (Waha::RichNative::Inbound::Call) dispara o toque
# do painel que chegou antes dela e ficou guardado (Waha::Ligacoes::ToquePendente, #3506). Assim o cartão aparece logo
# depois da linha, sem esperar um job agendado. O painel continua sem criar contato nem conversa: o toque usa a conversa
# que o conector já criou.
# Ouvinte síncrono (depois do commit da mensagem): para quase toda mensagem é só a conferência do tipo; para a linha de
# uma ligação, uma leitura no Redis e, havendo toque guardado, um job na fila (sem espera).
class Waha::Ligacoes::LinhaListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message.activity?

    call_id = call_id_da_linha(message)
    return if call_id.blank?

    pendente = Waha::Ligacoes::ToquePendente.tirar(message.inbox, call_id)
    Waha::Ligacoes::StatusJob.perform_later(*pendente) if pendente
  end

  private

  # A linha visível de uma ligação; o desfecho que chega depois vira atividade escondida e não conta.
  def call_id_da_linha(message)
    atributos = message.content_attributes.to_h
    resumo = atributos[Waha::RichNative::Inbound::Call::SUMMARY_KEY]
    return unless resumo.is_a?(Hash) && atributos[Waha::RichNative::Inbound::HIDDEN_KEY] != true

    resumo['call_id'].presence
  end
end
