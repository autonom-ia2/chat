# C6 (#3606): o cliente que já está com uma pessoa da equipe (a dona da conversa) liga, ninguém atende e a agente atende
# pela regra da caixa. A agente segue o papel, a base e as ferramentas dela como em qualquer ligação; este bloco só conta
# de quem é o cliente, para ela saber responder quando ele pedir por essa pessoa. É informação, não restrição (decisão
# do Rodrigo, 10/12). Sem dona, nada.
module Autonomia::Agents::Voz::ConversaComDona
  module_function

  def bloco(conversation)
    nome = conversation.assignee&.available_name.to_s.squish.presence
    return if nome.nil?

    <<~BLOCO.strip
      # Quem cuida deste cliente
      Esta conversa já está com #{nome}, da equipe.
      Se o cliente pedir por #{nome}, diga que #{nome} vai saber desta ligação e retorna o contato. Não prometa horário.
    BLOCO
  end
end
