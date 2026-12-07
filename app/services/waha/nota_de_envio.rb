# Callback `before_create` de Message (#3464, defeito achado no épico #3325). Quando o conector do WAHA comum não
# consegue mandar uma resposta ao WhatsApp (3 tentativas; o caso comum é a caixa desconectada), ele não marca a mensagem
# como falha: cria na conversa uma nota privada técnica, "⚠️ **Não foi possível enviar uma mensagem no WhatsApp.**",
# com `in_reply_to` apontando a mensagem que não saiu, "Tentativa 3/3", o link do job no motor e o erro da API.
# Quem atende via ✓ de enviada, um texto que não entende e nenhum botão de "Enviar de novo".
# No lugar:
# - a mensagem do `in_reply_to` (da mesma conversa, nossa, ainda como enviada) passa a não enviada, com o motivo e o
#   caminho em linguagem simples. Com a caixa desconectada (o erro da API diz que a sessão não está ativa), o texto diz
#   isso; outro motivo, um texto geral que leva ao mesmo caminho;
# - essa mudança NÃO vai ao conector como pedido de reenvio: ele lê assim todo `message_updated` com `external_error`,
#   nulo ou preenchido. A MARCA segura a chave fora do webhook da caixa (Waha::Conexoes::SoReenvioPedido) até a pessoa
#   tocar em "Enviar de novo" (Waha::Conexoes::Reenvio tira a marca);
# - a nota vira atividade escondida (Waha::RichNative::Inbound.hide!): sai da conversa, não sobe a conversa na lista,
#   não vai à IA nem ao webhook. O detalhe técnico (o job no motor) vai só para o log;
# - só a nota que o próprio conector cria, na caixa WAHA comum (Waha::RichNative::Inbound.from_connector?). Sem alvo
#   válido (sem `in_reply_to`, de outra conversa, já entregue, apagada ou editada), a nota fica como veio.
# As notas antigas, já gravadas, a tela mostra como uma linha curta (notaDoConector.js).
class Waha::NotaDeEnvio
  PREFIXO = '⚠️ **Não foi possível enviar uma mensagem no WhatsApp.**'.freeze
  MARCA = 'c2y_falha_no_whatsapp'.freeze
  TIPO_ESCONDIDO = 'send_failed'.freeze
  DADOS = 'Data: '.freeze
  FIM_DO_BLOCO = '```'.freeze
  SESSAO_ATIVA = 'WORKING'.freeze
  # Os estados do motor em que a sessão caiu e precisa de alguém. STARTING (reinício) é passageiro: vai com o texto geral.
  SESSAO_FORA = %w[FAILED STOPPED SCAN_QR_CODE].freeze
  TEXTOS = { desconectada: 'waha.send_failed.disconnected', outro: 'waha.send_failed.other' }.freeze
  COLUNAS_DA_NOTA = %w[message_type private content content_attributes processed_message_content].freeze

  def self.before_create(message)
    return unless nota_de_envio?(message)

    alvo = alvo_de(message)
    return unless alvo

    # Tudo o que se lê da nota vem antes da troca: depois dela, o texto é o do registro escondido.
    desconectada = sessao_desconectada?(message.content)
    job = Waha::NotaDoConector.job_do_motor(message.content)
    trocar(message, alvo, texto(message.account, desconectada ? :desconectada : :outro))
    registrar(message, alvo, desconectada, job)
  rescue StandardError => e
    # Os logs somem e o Sentry está desligado: a mensagem do erro vai junto (curta), o texto da nota nunca.
    Rails.logger.error("[waha] nota de envio do conector message=#{message.id.inspect} #{e.class}: #{e.message.to_s.truncate(200)}")
  end

  # A nota é montada antes, e a resposta é gravada por último. Um erro no meio deixa as duas como vieram: a gravação da
  # resposta volta no savepoint, e a nota volta aqui.
  def self.trocar(message, alvo, motivo)
    original = message.attributes.slice(*COLUNAS_DA_NOTA)
    begin
      esconder(message)
      marcar_nao_enviada(alvo, motivo) if alvo.sent?
    rescue StandardError
      message.assign_attributes(original)
      raise
    end
    Waha::RichNative::InternalWrite.mark!(message)
  end

  def self.nota_de_envio?(message)
    message.outgoing? && message.private? && message.content.is_a?(String) && message.content.start_with?(PREFIXO) &&
      Waha::RichNative::Inbound.waha_inbox?(message) && Waha::RichNative::Inbound.from_connector?(message)
  end

  # A mensagem que não saiu: nossa, da mesma conversa, como enviada (ou já como não enviada, que só perde a nota).
  # Entregue e lida saíram; a apagada e a editada (que saiu com o texto anterior) ficam como estão.
  def self.alvo_de(message)
    alvo_id = message.content_attributes.to_h['in_reply_to']
    return if alvo_id.blank?

    alvo = message.conversation.messages.where(message_type: :outgoing, private: false).find_by(id: alvo_id)
    return unless alvo && (alvo.sent? || alvo.failed?)

    atributos = alvo.content_attributes.to_h
    alvo unless atributos['deleted'] || atributos[Waha::RichNative::Edits::HISTORY_KEY].present?
  end

  # Num savepoint: uma falha aqui volta só esta gravação, e a nota é criada como veio.
  def self.marcar_nao_enviada(alvo, motivo)
    ActiveRecord::Base.transaction(requires_new: true) do
      alvo.with_lock do
        next unless alvo.sent?

        alvo.update!(status: :failed, content_attributes: alvo.content_attributes.to_h.merge('external_error' => motivo, MARCA => true))
      end
    end
  end

  # O erro que o conector repete da API do motor: "Data: {...}" com o JSON da resposta, até o fim do bloco. Sessão fora
  # é a resposta que espera a sessão ativa ("expected": ["WORKING"]) e encontrou um dos SESSAO_FORA.
  def self.sessao_desconectada?(content)
    erro = JSON.parse(content.split(DADOS, 2)[1].to_s.split(FIM_DO_BLOCO, 2).first.to_s)
    erro.is_a?(Hash) && Array(erro['expected']).include?(SESSAO_ATIVA) && SESSAO_FORA.include?(erro['status'])
  rescue JSON::ParserError
    false
  end

  def self.texto(account, tipo)
    chave = TEXTOS.fetch(tipo)
    I18n.t(chave, locale: account.locale, default: I18n.t(chave))
  end

  def self.esconder(message)
    Waha::RichNative::Inbound.hide!(message, TIPO_ESCONDIDO)
    message.content_attributes = message.content_attributes.to_h.except('external_error')
    message.send(:ensure_processed_message_content)
  end

  # Só o evento e o número do job no motor, nunca o link nem o resto da nota.
  def self.registrar(message, alvo, desconectada, job)
    Rails.logger.warn("[waha] resposta não enviada ao WhatsApp account=#{message.account_id} inbox=#{message.inbox_id} " \
                      "conversation=#{message.conversation_id} message=#{alvo.id} desconectada=#{desconectada} " \
                      "job=#{job}")
  end
end
