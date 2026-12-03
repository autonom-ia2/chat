# #3325 — As operações internas do conector do WAHA: o que ele lê como pedido de serviço, e não como mensagem ao cliente.
#
# Porta única para o nosso servidor pedir uma:
#
#   Waha::OperacaoInterna.pedir!(conversation: conversa, operacao: 'texto da operação, sem o prefixo') # => Message
#
# A conversa diz a caixa e o alcance (a de um contato, ou a "Integração WhatsApp" para a caixa inteira). A mensagem nasce
# junto com a autorização, que fica no Redis pelo id dela, fora da mensagem: nenhum parâmetro de API a escreve. Vale para
# um envio. Reenviar a mensagem não repete a operação: quem quer de novo chama `pedir!`.
# Quem confere é o Waha::VerificacaoDeOrigem.
module Waha::OperacaoInterna
  ENVIO = 'message_created'.freeze
  EVENTOS = [ENVIO, 'message_updated'].freeze
  # Onde o conector lê o chat do contato (src/apps/chatwoot/client/ids.ts, WAHA 2026.9.2).
  CHAVES_DO_CHAT = %w[waha_whatsapp_chat_id waha_whatsapp_jid waha_whatsapp_lid].freeze
  VALIDADE = 1.day

  module_function

  def pedir!(conversation:, operacao:)
    raise ArgumentError, 'a conversa não é de uma caixa WAHA' unless conversation.inbox.channel.try(:waha_provider?)

    # A autorização é gravada antes do commit, e o evento da mensagem só sai depois dele.
    Message.transaction do
      message = conversation.messages.create!(account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                              message_type: :outgoing, content: "#{Waha::Config.internal_prefix}#{operacao}")
      ::Redis::Alfred.setex(chave(message.id), '1', VALIDADE)
      message
    end
  end

  def autorizada?(message_id)
    ::Redis::Alfred.exists?(chave(message_id))
  end

  # O conector leria este webhook como operação interna? A mesma leitura dele (chatwoot.webhook.controller.ts), feita só
  # no payload, que é o que ele recebe. `== true` é o valor que o conector e o painel gravam nas duas marcas.
  def operacao?(dados)
    return false unless EVENTOS.include?(dados[:event])

    apagada = dados.dig(:content_attributes, :deleted) == true
    return false if ignorada_pelo_conector?(dados, apagada)

    conversa_tecnica?(dados) || (!apagada && dados[:content].to_s.start_with?(Waha::Config.internal_prefix))
  end

  # Recebida, nota interna e o que já saiu pelo celular.
  def ignorada_pelo_conector?(dados, apagada)
    dados[:message_type].to_s == 'incoming' || dados[:private] ||
      (dados.dig(:content_attributes, :external_echo) == true && !apagada)
  end

  def conversa_tecnica?(dados)
    contato = dados.dig(:conversation, :meta, :sender)
    return false if contato.blank?

    [contato[:identifier], *contato[:custom_attributes].to_h.values_at(*CHAVES_DO_CHAT)].include?(Waha::IntegracaoDoConector::IDENTIFIER)
  end

  def chave(message_id)
    "waha:operacao_interna:#{message_id}"
  end
end
