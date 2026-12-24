# A pergunta do cliente que está parada com a equipe (#4148). `message_id` é a mensagem em que o agente consultou, e quando faltava saber quem
# é o cliente ela pode ser a do CPF: a pergunta está na primeira da sequência.
class Carteira::ComAEquipe::Pergunta
  EQUIPE = Carteira::ComAEquipe
  NO_TEXTO = 100
  # A sequência de pedidos de dados é de uma conversa só.
  SEQUENCIA = 1.day
  PASSOS = 10
  # Daqui para cima, os números podem ser um CPF.
  DIGITOS_DE_DOCUMENTO = 11

  def initialize(registro)
    @registro = registro
  end

  def mensagem
    return @mensagem if defined?(@mensagem)

    @mensagem = Message.find_by(id: primeiro.message_id, conversation_id: @registro.conversation_id)
  end

  # O que ele escreveu ou falou em áudio; do texto longo, o fim, onde a pergunta costuma estar. nil: não há, ou a mensagem
  # traz um documento, que não vai para a faixa.
  def texto
    lido = [mensagem&.content, *mensagem&.attachments&.map { |anexo| anexo.meta.to_h['transcribed_text'] }].compact_blank.join(' ').squish
    lido.reverse.truncate(NO_TEXTO, separator: ' ', omission: '…').reverse if lido.present? && !so_dados?(lido)
  end

  private

  def primeiro
    registros = Autonomia::Agents::AgentEvent.seguro_com_a_equipe.where(conversation_id: @registro.conversation_id)
    desta = registros.where(message_id: @registro.message_id).minimum(:id) || @registro.id
    antes = registros.where(id: ...desta, created_at: SEQUENCIA.before(@registro.created_at)..).order(id: :desc).limit(PASSOS)
    antes.take_while { |registro| registro.metadata.to_h.values_at('passo', 'motivo') == [EQUIPE::PEDINDO, EQUIPE::QUEM] }.last || @registro
  end

  def so_dados?(lido)
    lido.delete(Carteira::ClienteDoNumero::FORA_DE_DIGITO).size >= DIGITOS_DE_DOCUMENTO || lido.upcase == lido.downcase ||
      Carteira::DadosDoSegurado.placa?(Carteira::ClienteDoNumero.placa(lido))
  end
end
