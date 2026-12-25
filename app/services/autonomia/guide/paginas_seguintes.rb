# As páginas seguintes da mesma leitura, quando ainda cabem na resposta (#4082).
#
# A plataforma entrega de 15 em 15 ou de 25 em 25. Quem pede poucos campos quer a lista, e cada página custava uma ida
# inteira ao modelo (4 a 5 segundos); ler a seguinte aqui custa uma fração disso.
#
# Só entra página INTEIRA: a que não coube fica para o modelo pedir, e o aviso diz qual é a próxima.
class Autonomia::Guide::PaginasSeguintes
  MAX_PAGINAS = 20
  # Tempo para começar a ler mais uma página. Numa plataforma lenta, o que já veio é entregue.
  PRAZO = 8

  # `resumir`: do corpo para um `Resumo`. O bloco de `texto` lê a página de número n e devolve a resposta da plataforma.
  # `item`: o id do único item que interessa. A lista de várias páginas mostra o começo de um texto comprido, e a releitura
  # dele não sabe em que página ele estava.
  # `primeira`: a página que `corpo` já é.
  def initialize(corpo:, filtros:, resumir:, item: nil, primeira: nil)
    @corpo = corpo
    @filtros = filtros
    @resumir = resumir
    @item = item.presence&.to_s
    @paginas = 1
    @primeira = [primeira.to_i, 1].max
    # Os itens das páginas de antes, pelo tamanho desta: sem eles, a última página pareceria incompleta.
    @de_antes = (@primeira - 1) * lista_em(dados_de(corpo)).to_a.size
  end

  def texto(&)
    comeco = agora
    escolhido = resumo_de(@corpo)
    @acabou = false
    while cabe_outra?(escolhido) && agora - comeco < PRAZO
      proximo = com_mais_uma(&)
      break if proximo.nil?

      @corpo, escolhido = proximo
      @paginas += 1
    end
    nao_achei_o_item || "#{escolhido.texto}#{aviso}"
  end

  private

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def resumo_de(corpo) = @resumir.call(corpo)

  # Existe mais, tudo o que veio coube e, pelo tamanho médio, outra página também cabe.
  def cabe_outra?(resumo)
    return false if @paginas >= MAX_PAGINAS || !falta_ler?
    return !veio_o_item? if @item

    texto = resumo.texto
    itens = lista_em(dados_de(@corpo)).size
    !resumo.cortou? && itens + (itens / @paginas) <= ::Autonomia::Guide::Resumo::MAX_ITENS &&
      texto.length + (texto.length / @paginas) <= resumo.teto
  end

  # A última página que já veio.
  def ultima = @primeira + @paginas - 1

  def veio_o_item? = lista_em(dados_de(@corpo)).any? { |item| item['id'].to_s == @item }

  def falta_ler?
    return false if @acabou

    dados = dados_de(@corpo)
    lista = lista_em(dados)
    return false if lista.blank? || !lista.all?(Hash)

    total = total_de(dados, lista)
    !total.ultima_pagina? && (total.valor.nil? || total.valor > @de_antes + lista.size)
  end

  def total_de(dados, lista) = ::Autonomia::Guide::TotalDaLeitura.new(dados, filtros: @filtros, vieram: lista.size)

  # -> [corpo, resumo] com a página seguinte junto, ou nil quando ela não veio, não trouxe nada novo ou não coube.
  def com_mais_uma
    resposta = yield(ultima + 1)
    return if resposta.codigo.to_i != 200

    dados = dados_de(resposta.corpo)
    juntos = juntar(lista_em(dados_de(@corpo)), lista_em(dados))
    return if juntos.nil?

    # A contagem da última página é a mais nova, e é ela que diz se ainda existe outra.
    lista_em(dados).replace(juntos)
    corpo = JSON.generate(dados)
    resumo = resumo_de(corpo)
    resumo.texto
    [corpo, resumo] unless resumo.cortou?
  rescue StandardError => e
    # O que já veio vale: a página que falhou fica para a próxima leitura.
    Rails.logger.warn("[autonomia][guide][paginas] #{e.class}")
    nil
  end

  def juntar(lidos, pagina)
    ids = lidos.pluck('id')
    novos = Array(pagina).select { |item| item.is_a?(Hash) && item['id'].present? && ids.exclude?(item['id']) }
    # Página sem nada novo: a lista acabou, ou a leitura não tem página e devolveu a mesma.
    @acabou = novos.empty?
    lidos + novos unless @acabou
  end

  # Resposta que não é JSON (planilha exportada) não tem página: nil, e vai o que o `Resumo` fez dela.
  def dados_de(corpo)
    JSON.parse(corpo.to_s)
  rescue JSON::ParserError
    nil
  end

  def lista_em(dados) = ::Autonomia::Guide::Resumo.lista_em(dados)

  # Diz até onde procurou: sem isso, o modelo relia de uma em uma as páginas que já foram lidas aqui.
  def nao_achei_o_item
    lista = lista_em(dados_de(@corpo))
    return if @item.nil? || !lista.is_a?(Array) || !lista.all?(Hash) || veio_o_item?

    lidas = @paginas == 1 ? 'na página 1' : "nas páginas 1 a #{@paginas}"
    resto = falta_ler? ? "A próxima, se existir, é a página #{@paginas + 1}." : 'A lista acaba aí: confira o id e os filtros.'
    "O item #{@item} não está #{lidas} desta leitura, já lidas até o fim: não leia de novo. #{resto}"
  end

  def aviso
    return if @item || (@paginas == 1 && @primeira == 1) || !falta_ler?

    " [NOTA INTERNA, não repita: aqui estão as páginas #{@primeira} a #{ultima}, e a lista NÃO está completa#{quantos_faltam}: não conte " \
      "estes itens como o total. Para ver o resto, leia a página #{ultima + 1}.]"
  end

  # Só com o total da plataforma: sem ele, não se sabe quantos faltam.
  def quantos_faltam
    dados = dados_de(@corpo)
    lista = lista_em(dados)
    total = total_de(dados, lista).valor
    " (faltam #{total - @de_antes - lista.size})" if total
  end
end
