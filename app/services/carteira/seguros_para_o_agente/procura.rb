# A pergunta do cliente procurada no texto da apólice (#4184; Carteira::Coberturas::Procura), como o agente a lê: os trechos escritos
# nela, ou o que dizer quando não há nenhum.
module Carteira::SegurosParaOAgente::Procura
  DELE = 'do seguro dele'.freeze
  GERAL = 'regra geral'.freeze
  NAO_APARECE = 'olhei a apólice inteira e isso não está escrito nela: responda que não aparece na apólice dele. É a resposta, não chame a equipe'
                .freeze
  NAO_DEU = 'não deu para confirmar isso no texto da apólice: diga o que você já sabe dela e passe a pergunta para a equipe'.freeze
  # Vai depois dos trechos: a exclusão que ficou de fora pode mudar a resposta.
  FALTOU = 'a apólice traz mais uma condição sobre isso, que não veio aqui: conte o que está escrito acima, sem garantir que está coberto, e ' \
           'passe a pergunta para a equipe confirmar o resto'.freeze

  # Vai com os trechos, quando a apólice inteira foi lida e tudo conferiu: ela inclui a peça e não conta como quebrou, e o agente tratava
  # isso como dúvida.
  COMO_RESPONDER = 'é o que a apólice diz sobre isso. Se um trecho do seguro dele inclui a peça ou a situação, responda que o seguro cobre, ' \
                   'com a franquia. A exclusão só tira o que ela mesma nomeia: diga-a quando é o caso dele. A apólice não descreve cada ' \
                   'jeito de quebrar ou perder, e isso não é dúvida: responda com o que está aqui'.freeze

  module_function

  # espaco: quantos caracteres os trechos podem ocupar (o maior trecho cabe). -> { procura: [{ pagina:, de:, diz: }], como_responder: }, com
  # FALTOU no fim quando algum ficou de fora, ou { procura: } com uma das outras frases.
  def do_seguro(apolice, pergunta, espaco)
    achado = Carteira::Coberturas::Procura.new(apolice).call(pergunta)
    return { procura: NAO_APARECE } if achado&.nada?

    trechos = achado&.trechos.to_a
    cabem = os_que_vao(trechos, espaco)
    return { procura: NAO_DEU } if cabem.empty?

    faltou = achado.faltou || ficou_de_fora?(trechos, cabem)
    { procura: escritos(cabem, faltou: faltou), como_responder: (COMO_RESPONDER if achado.inteiro && !faltou) }.compact
  end

  def escritos(trechos, faltou:) = [*trechos.map { |um| em_texto(um) }, *(FALTOU if faltou)]

  # Cada linha da tabela volta com a tabela em volta: a mesma, três vezes, tomava o lugar da exclusão (#4204).
  def sem_repetir(trechos)
    maiores = trechos.sort_by { |trecho| -trecho['trecho'].length }
    trechos & maiores.each_with_object([]) { |trecho, ficam| ficam << trecho unless dentro_de_algum?(trecho['trecho'], trecho, ficam) }
  end

  # O maior pode encurtar e perder o que tinha dentro: aí vão todos, se couberem.
  def os_que_vao(trechos, espaco)
    vias = [sem_repetir(trechos), trechos].map { |lista| que_cabem(lista, espaco) }
    vias.find { |via| !ficou_de_fora?(trechos, via) } || vias.first
  end

  # O curto pode juntar dois lugares da página, e aí não está dentro do inteiro: vale um dos dois.
  def ficou_de_fora?(trechos, cabem)
    trechos.any? { |trecho| trecho.values_at('trecho', 'curto').compact.none? { |texto| dentro_de_algum?(texto, trecho, cabem) } }
  end

  def dentro_de_algum?(texto, trecho, outros)
    outros.any? do |outro|
      trecho.values_at('pagina', 'do_seguro') == outro.values_at('pagina', 'do_seguro') && outro['trecho'].squish.include?(texto.squish)
    end
  end

  # Não cabem todos: os últimos vão com menos da tabela em volta, antes de algum ficar de fora.
  def que_cabem(trechos, espaco)
    trechos = trechos.dup
    trechos.each_index.reverse_each do |posicao|
      break if trechos.sum { |um| um['trecho'].length } <= espaco

      trechos[posicao] = trechos[posicao].merge('trecho' => trechos[posicao]['curto'] || trechos[posicao]['trecho'])
    end
    tamanho = 0
    trechos.take_while { |um| (tamanho += um['trecho'].length) <= espaco }
  end

  def em_texto(trecho) = { pagina: trecho['pagina'], de: trecho['do_seguro'] ? DELE : GERAL, diz: trecho['trecho'].squish }
end
