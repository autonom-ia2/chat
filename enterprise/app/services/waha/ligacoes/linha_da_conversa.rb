# A linha da ligação na conversa (#3502). Quem a cria é o conector da caixa WAHA (Waha::RichNative::Inbound::Call, uma
# atividade com `waha_call_summary`, que não vai a webhook nem dispara a IA). O atendimento pelo painel não cria outra:
# acrescenta nela quem atendeu, quanto durou e se caiu, para a conversa mostrar "Ligação atendida por Marina · 3 min".
# As chaves acrescentadas (Inbound::Call::PAINEL_KEYS) ficam quando o conector reescreve a linha depois.
module Waha::Ligacoes::LinhaDaConversa
  SUMMARY_KEY = Waha::RichNative::Inbound::Call::SUMMARY_KEY
  # Até quando procurar a linha: a ligação mais longa que se espera atender pelo painel.
  JANELA = 6.hours
  # `messages.content_attributes` é json gravado como texto pelo `store ... coder: JSON` do Message: o valor no banco é
  # uma string JSON. Desembrulha antes de ler as chaves (como o scope Message.not_forwarded).
  ATRIBUTOS = "(messages.content_attributes #>> '{}')::jsonb".freeze

  module_function

  # A linha visível desta ligação na caixa, ou nil (o conector ainda não a entregou).
  def achar(inbox, call_id)
    inbox.messages.where(message_type: :activity).where('messages.created_at > ?', JANELA.ago)
         .where("#{ATRIBUTOS} -> ? ->> ? = ?", SUMMARY_KEY, 'call_id', call_id.to_s)
         .where("COALESCE(#{ATRIBUTOS} ->> ?, '') <> 'true'", Waha::RichNative::Inbound::HIDDEN_KEY)
         .reorder(id: :desc).first
  end

  # Atendida pelo painel: a linha passa a "atendida" (ou "encerrada", no fim) com o nome de quem atendeu.
  def atualizar!(inbox, call_id, estado, extras)
    linha = achar(inbox, call_id)
    return if linha.nil?

    atual = linha.content_attributes.to_h[SUMMARY_KEY].to_h
    resumo = Waha::RichNative::Inbound::Call.summary(call_id.to_s, estado, atual['is_video'] == true, atual['at'])
    resumo = resumo.merge(atual.slice(*Waha::RichNative::Inbound::Call::PAINEL_KEYS)).merge(extras.compact.stringify_keys)
    Waha::RichNative::Inbound::Call.update_line!(linha, resumo)
  end

  # Acrescenta na linha sem mudar o estado dela (#3530: a agente não pôde atender, e a ligação segue tocando). Lê e
  # grava sob a mesma trava: se o conector acabou de gravar "perdida" ou "encerrada", o estado novo fica e ganha o
  # motivo, em vez de um "tocando" antigo apagar o fim da ligação.
  def acrescentar!(inbox, call_id, extras)
    linha = achar(inbox, call_id)
    return if linha.nil?

    linha.with_lock do
      atual = linha.content_attributes.to_h[SUMMARY_KEY]
      next unless Waha::RichNative::Inbound::Call.state_of(atual)

      Waha::RichNative::Inbound::Call.update_line!(linha, atual.merge(extras.compact.stringify_keys))
    end
  end
end
