# O QUE VOLTA AO AGENTE da memória sob demanda (#3824): os trechos montados dos itens achados, do banco, até o teto
# (~6 mil caracteres no texto, ~2 mil na voz), contando a resposta inteira, com o aviso. Um por busca.
#
# Cada trecho é a mensagem achada e as VIZINHAS de cada lado na mesma conversa, mesmo quando outra conversa do contato
# se intercala no tempo. A achada leva mais espaço (o dado pode estar no fim dela): com vizinhas, 35% do teto, e cada
# vizinha um doze avos (500 caracteres no texto, ~166 na voz); sozinha, tudo o que cabe depois do aviso. O primeiro
# trecho sempre entra: se não cabe com as vizinhas, vai só a achada, cortada no que sobra.
class Autonomia::Agents::HistoricoDoCliente::Saida
  VIZINHAS = 2

  def self.nada = { aviso: Autonomia::Agents::HistoricoDoCliente::NADA, trechos: [], tem_mais: false }

  def initialize(itens, teto)
    @itens = itens
    @teto = teto
  end

  # O índice e as vizinhas de cada lado na mesma conversa, em ordem do tempo.
  def vizinhas(indice)
    mesma = por_conversa.fetch(@itens[indice].conversation_id)
    posicao = mesma.index(indice)
    mesma[[posicao - VIZINHAS, 0].max..(posicao + VIZINHAS)]
  end

  # `achados`: índices dos itens, na ordem de utilidade. Os trechos saem em ordem do tempo.
  def montar(achados)
    trechos, sobrou = trechos(achados)
    return self.class.nada if trechos.empty?

    envelope(trechos.sort_by(&:first).map(&:last), sobrou)
  end

  private

  def por_conversa
    @por_conversa ||= (0...@itens.size).group_by { |i| @itens[i].conversation_id }
  end

  def envelope(trechos, sobrou) = { aviso: Autonomia::Agents::HistoricoDoCliente::AVISO, trechos: trechos, tem_mais: sobrou }

  # [[índice, trecho], ...] na ordem de utilidade e se algum achado ficou de fora. O achado que já está dentro de um
  # trecho anterior (como vizinha) não abre outro.
  def trechos(achados)
    escolhidos = []
    usados = []
    sobrou = false
    achados.each do |indice|
      next if usados.include?(indice)

      faixa, trecho = escolhidos.empty? ? primeiro(indice) : seguinte(indice, usados)
      next sobrou = true unless cabe?(escolhidos.map(&:last) + [trecho])

      escolhidos << [indice, trecho]
      usados.concat(faixa)
    end
    [escolhidos, sobrou]
  end

  # O primeiro achado: com as vizinhas se cabe; senão só ele, cortado no que sobra.
  def primeiro(indice)
    trecho = trecho(indice, vizinhas(indice))
    return [vizinhas(indice), trecho] if cabe?([trecho])

    [[indice], encolher(trecho(indice, [indice]))]
  end

  def seguinte(indice, usados)
    faixa = vizinhas(indice) - usados
    [faixa, trecho(indice, faixa)]
  end

  # Medido com `tem_mais: false`, o mais longo dos dois: a resposta cabe no teto com qualquer um.
  def cabe?(trechos) = envelope(trechos, false).to_json.length <= @teto

  # Aspas e quebras dobram no JSON: a achada perde o que ainda sobra. Cada caractere tirado tira ao menos um do JSON.
  def encolher(trecho)
    sobra = envelope([trecho], false).to_json.length - @teto
    return trecho if sobra <= 0

    fala = trecho[:falas].first
    trecho.merge(falas: [fala.merge(texto: fala[:texto].truncate([fala[:texto].length - sobra - 3, 10].max))])
  end

  def trecho(indice, faixa)
    achada = faixa == [indice] ? @teto - Autonomia::Agents::HistoricoDoCliente::AVISO.length - 200 : (@teto * 0.35).to_i
    falas = faixa.map { |i| { quem: @itens[i].quem, texto: @itens[i].texto.truncate(i == indice ? achada : @teto / 12) } }
    { quando: @itens[indice].momento, onde: @itens[indice].onde, falas: falas }
  end
end
