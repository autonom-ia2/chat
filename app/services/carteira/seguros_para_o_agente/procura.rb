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

  # Vai com os trechos, quando não faltou nenhum: a apólice inclui a peça e não conta como ela quebrou, e o agente tratava isso como dúvida.
  COMO_RESPONDER = 'é o que a apólice diz sobre isso. Se um trecho do seguro dele inclui a peça ou a situação, responda que o seguro cobre, ' \
                   'com a franquia e a exclusão que estiver escrita. Ela não descreve cada jeito de quebrar ou perder, e isso não é dúvida: ' \
                   'responda com o que está aqui, sem procurar mais e sem dizer que não confirmou'.freeze

  module_function

  def com_o_que_fazer(achado)
    { procura: achado, como_responder: (COMO_RESPONDER if achado.is_a?(Array) && achado.exclude?(FALTOU)) }.compact
  end

  # espaco: quantos caracteres os trechos podem ocupar (o maior trecho cabe). -> [{ pagina:, de:, diz: }] com FALTOU no fim quando algum ficou
  # de fora, ou uma das outras frases.
  def do_seguro(apolice, pergunta, espaco)
    achado = Carteira::Coberturas::Procura.new(apolice).call(pergunta)
    return NAO_DEU if achado.nil?
    return achado.nada? ? NAO_APARECE : NAO_DEU if achado.trechos.empty?

    cabem = que_cabem(achado.trechos, espaco)
    cabem.empty? ? NAO_DEU : escritos(cabem, faltou: achado.faltou || cabem.size < achado.trechos.size)
  end

  def escritos(trechos, faltou:) = [*trechos.map { |um| em_texto(um) }, *(FALTOU if faltou)]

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
