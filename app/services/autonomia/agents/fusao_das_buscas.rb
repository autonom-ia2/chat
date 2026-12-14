# #3590 — junta as buscas da mesma vez (a mensagem como veio e a reescrita com o assunto da conversa) pela posição: cada
# lista dá 1 / (60 + posição) a cada trecho, como na BuscaHibrida, com peso igual. O trecho que as duas acham sobe, e o
# 1º de cada uma fica entre os primeiros: a reescrita acha a continuação ("e o retrovisor?"), e a mensagem como veio segura
# o trecho certo quando a reescrita puxa da conversa o que a mensagem nova não disse.
module Autonomia::Agents::FusaoDasBuscas
  module_function

  # A busca de cada pergunta (o bloco), fundida. `tolerante` (o atendimento): a busca que falhar fica de fora e as outras
  # seguem; só quando todas falham o erro sobe, como com uma pergunta só. Quem mede vê toda falha.
  # No atendimento, as buscas dividem o orçamento do embedding do turno (o bloco recebe de quando ele conta): a seguinte
  # só começa se uma tentativa inteira ainda couber, e o turno não espera mais que com uma pergunta só.
  def de_cada_uma(perguntas, tolerante:)
    inicio = Autonomia::Agents::VetorDaPergunta.agora
    erros = []
    listas = perguntas.each_with_index.filter_map do |pergunta, indice|
      next if sem_tempo?(tolerante, indice, inicio)

      yield(pergunta, inicio)
    rescue Autonomia::Agents::EmbeddingService::EmbeddingError, Autonomia::Agents::Retriever::RetrievalError => e
      raise unless tolerante

      erros << e
      nil
    end
    raise erros.last if listas.empty?

    fundir(listas)
  end

  def sem_tempo?(tolerante, indice, inicio)
    tolerante && indice.positive? && !Autonomia::Agents::VetorDaPergunta.cabe_no_orcamento?(inicio)
  end

  # listas: os trechos de cada busca, na ordem dela. O trecho que mais de uma acha fica com a menor distância: quem lê a
  # distância para decidir (o Answerer) vê o casamento mais forte. No empate de pontos, vale a ordem em que apareceu (a
  # mensagem como veio primeiro).
  def fundir(listas)
    pontos = Hash.new(0.0)
    trechos = {}
    listas.each do |lista|
      lista.each_with_index do |trecho, posicao|
        pontos[trecho.id] += 1.0 / (Autonomia::Agents::BuscaHibrida::RRF_K + posicao + 1)
        trechos[trecho.id] = trecho if mais_perto?(trecho, trechos[trecho.id])
      end
    end
    trechos.values.each_with_index.sort_by { |trecho, ordem| [-pontos[trecho.id], ordem] }.map(&:first)
  end

  # Sem distância (o trecho só da busca por palavra, #2850) perde para o que tem.
  def mais_perto?(trecho, atual)
    return true if atual.nil?
    return false if trecho.neighbor_distance.nil?

    atual.neighbor_distance.nil? || trecho.neighbor_distance < atual.neighbor_distance
  end
end
