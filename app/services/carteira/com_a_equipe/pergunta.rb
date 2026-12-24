# A pergunta do cliente que está parada com a equipe (#4148). `message_id` é a mensagem em que o agente consultou, e quando faltava saber quem
# é o cliente ela pode ser a do CPF: a pergunta está numa anterior da sequência.
class Carteira::ComAEquipe::Pergunta
  EQUIPE = Carteira::ComAEquipe
  NO_TEXTO = 120
  # A sequência de pedidos de dados é de uma conversa só.
  SEQUENCIA = 1.day
  PASSOS = 10
  # Daqui para cima, os números podem ser um CPF.
  DIGITOS_DE_DOCUMENTO = 11

  def initialize(registro)
    @registro = registro
  end

  # A que ele fez por último: a mensagem só com o CPF ou a placa responde ao agente, e a pergunta é a de antes dela.
  def mensagem
    return @mensagem if defined?(@mensagem)

    mensagens = da_sequencia
    @mensagem = mensagens.find { |uma| lido_em(uma).present? && !so_dados?(lido_em(uma)) } || mensagens.first
  end

  # O que ele escreveu ou falou em áudio; do texto longo, o fim, onde a pergunta costuma estar. nil: não há, ou a mensagem
  # traz um documento, que não vai para a faixa.
  def texto
    lido = lido_em(mensagem)
    lido.reverse.truncate(NO_TEXTO, separator: ' ', omission: '…').reverse if lido.present? && !so_dados?(lido)
  end

  private

  def lido_em(uma)
    [uma&.content, *uma&.attachments&.map { |anexo| anexo.meta.to_h['transcribed_text'] }].compact_blank.join(' ').squish
  end

  # As mensagens dele em que o agente consultou enquanto não sabia quem ele é, da última para a primeira.
  def da_sequencia
    ids = [@registro, *enquanto_faltava_saber_quem_e].map(&:message_id).uniq
    Message.incoming.where(id: ids, conversation_id: @registro.conversation_id).includes(:attachments).index_by(&:id).values_at(*ids).compact
  end

  def enquanto_faltava_saber_quem_e
    registros = Autonomia::Agents::AgentEvent.seguro_com_a_equipe.where(conversation_id: @registro.conversation_id)
    desta = registros.where(message_id: @registro.message_id).minimum(:id) || @registro.id
    antes = registros.where(id: ...desta, created_at: SEQUENCIA.before(@registro.created_at)..).order(id: :desc).limit(PASSOS)
    antes.take_while { |registro| registro.metadata.to_h.values_at('passo', 'motivo') == [EQUIPE::PEDINDO, EQUIPE::QUEM] }
  end

  def so_dados?(lido)
    lido.delete(Carteira::ClienteDoNumero::FORA_DE_DIGITO).size >= DIGITOS_DE_DOCUMENTO || lido.upcase == lido.downcase ||
      Carteira::DadosDoSegurado.placa?(Carteira::ClienteDoNumero.placa(lido))
  end
end
