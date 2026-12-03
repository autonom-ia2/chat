# #3325 — As operações internas do conector do WAHA, com uma porta única para o nosso servidor pedir uma:
#
#   Waha::OperacaoInterna.pedir!(conversation: conversa, operacao: 'texto da operação, sem o prefixo') # => Message
#
# A conversa diz a caixa e o alcance (a de um contato, ou a "Integração WhatsApp" para a caixa inteira). A mensagem nasce
# junto com a autorização, que fica no Redis pelo id dela, fora da mensagem: nenhum parâmetro de API a escreve. Vale para
# um envio só. Reenviar a mensagem não repete a operação: quem quer de novo, ou quer tentar depois de uma falha, chama
# `pedir!` outra vez. Quem confere é o Waha::VerificacaoDeOrigem.
module Waha::OperacaoInterna
  ENVIO = 'message_created'.freeze
  ATUALIZACAO = 'message_updated'.freeze
  CHAVES_DO_CHAT = %w[waha_whatsapp_chat_id waha_whatsapp_jid waha_whatsapp_lid].freeze
  # O que o conector lê como "não" numa marca. Todo o resto é "sim", inclusive texto, lista e objeto vazio.
  FALSOS = [nil, false, 0, ''].freeze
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

  # Verdadeiro uma vez só por mensagem autorizada, mesmo que o job rode de novo. É marcada antes do envio: se o processo
  # cair no meio, a operação não se repete. Quem pede confirma pelo retorno do conector, não pelo status da mensagem.
  def usar_autorizacao(message_id)
    autorizada?(message_id) && ::Redis::Alfred.set("#{chave(message_id)}:usada", '1', nx: true, ex: VALIDADE)
  end

  # O webhook leva uma operação interna? A mesma leitura do conector, feita no payload, que é o que ele recebe.
  def operacao?(dados)
    apagada = sim?(dados.dig(:content_attributes, :deleted))
    return false if !evento_lido?(dados) || descartada?(dados, apagada)

    conversa_tecnica?(dados) || (!apagada && dados[:content].to_s.start_with?(Waha::Config.internal_prefix))
  end

  # Recebida, nota interna e o que já saiu pelo celular.
  def descartada?(dados, apagada)
    dados[:message_type].to_s == 'incoming' || dados[:private] ||
      (sim?(dados.dig(:content_attributes, :external_echo)) && !apagada)
  end

  # Da atualização, o conector só lê a que traz `external_error`, nulo ou preenchido.
  def evento_lido?(dados)
    return dados[:event] == ENVIO unless dados[:event] == ATUALIZACAO

    atributos = dados[:content_attributes] || {}
    atributos.key?(:external_error) && (atributos[:external_error].nil? || sim?(atributos[:external_error]))
  end

  def conversa_tecnica?(dados)
    contato = dados.dig(:conversation, :meta, :sender)
    return false if contato.blank?

    [contato[:identifier], *contato[:custom_attributes].to_h.values_at(*CHAVES_DO_CHAT)].include?(Waha::IntegracaoDoConector::IDENTIFIER)
  end

  def sim?(valor)
    FALSOS.exclude?(valor)
  end

  def chave(message_id)
    "waha:operacao_interna:#{message_id}"
  end
end
