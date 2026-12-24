# #3237: a busca na web da OpenAI devolve links com `utm_source=openai` e, às vezes, em markdown `[texto](url)`. Isso
# chegava ao cliente no WhatsApp. Aqui sai só essa marca (os outros parâmetros ficam, na mesma ordem) e o link em markdown
# vira o endereço puro. Sem regex novo: o ReplyChunker já sabe achar a URL no texto, e a URL é lida com o parser do Ruby.
#
# #3279: a citação da busca vem como `([site](url))`. Tirado o markdown, sobrava `(https://...)` no fim da frase ou num
# balão sozinho, e o cliente via o endereço entre parênteses. O endereço que ocupa um par de parênteses inteiro sai sem
# eles; parêntese com texto junto (`(veja https://...)`) fica como está.
module Autonomia::Agents::Answerer::LinkSemMarca
  PARAMETRO = 'utm_source'.freeze
  VALOR = 'openai'.freeze
  # Pontuação do texto que a URL achada pode ter engolido no fim.
  PONTUACAO_FINAL = ').,;!?'.freeze
  # O que abre um item de lista.
  MARCADORES = ['-', '*', '•'].freeze
  # O que pode ficar em volta de `(https://...)` para o par sair (`sem_parenteses`).
  ANTES_DO_PAR = [' ', "\n"].freeze
  DEPOIS_DO_PAR = [' ', "\n", "\r", '.', ',', ';', ':', '!', '?'].freeze

  module_function

  # `sem_citacao`: a citação da busca `([site](url))` some inteira, com o espaço antes, em vez de virar o endereço.
  # Com `:da_busca` (#4184), só a que tem a marca da busca: o link da apólice, da base ou da instrução fica.
  # `clicavel` (#4083): quem lê é a tela do Guia, que mostra o link com o nome dele. Sai só a marca; o markdown fica.
  def limpar(texto, sem_citacao: false, clicavel: false)
    return texto unless texto.is_a?(String) && texto.include?('http')
    return sem_marcas(texto) if clicavel

    base = sem_citacao ? sem_citacoes(texto, so_da_busca: sem_citacao == :da_busca) : texto
    sem_parenteses(sem_marcas(sem_markdown(base)))
  end

  def sem_marcas(texto) = texto.gsub(Autonomia::Agents::Operate::ReplyChunker::URL_REGEX) { |achado| limpar_url(achado) }

  def sem_citacoes(texto, so_da_busca: false)
    saida = texto.dup
    desde = 0
    while (meio = saida.index('](http', desde))
      abre, fecha = link_em(saida, meio)
      sai = citacao?(saida, abre, fecha) && (!so_da_busca || da_busca?(saida[(meio + 2)...fecha]))
      desde = sai ? tirar_citacao(saida, abre, fecha, so_da_busca) : meio + 1
    end
    saida
  end

  # -> de onde a procura segue.
  def tirar_citacao(saida, abre, fecha, so_da_busca)
    inicio = abre - 1
    inicio -= 1 while inicio.positive? && saida[inicio - 1] == ' '
    linha = linha_da_citacao(saida, inicio, fecha + 2) if so_da_busca
    return e_a_resposta?(saida, linha, fecha + 2) ? fecha + 2 : sem_a_linha(saida, linha, fecha + 2) if linha

    troca = troca_da_citacao(saida, inicio, fecha, saida[(saida.index('](http', abre) + 2)...fecha])
    saida[inicio..(fecha + 1)] = troca
    inicio + troca.length
  end

  # A citação que fecha a linha e está sozinha nela, ou logo depois de "...:", é o link da resposta: fica o endereço
  # (na linha de baixo, depois dos dois-pontos), para a frase não ficar sem o link. A colada em texto some.
  def troca_da_citacao(saida, inicio, fecha, url)
    return '' unless fim_da_linha?(saida, fecha + 2)
    return url if inicio.zero? || saida[inicio - 1] == "\n"
    return "\n#{url}" if anuncia?(saida[0...inicio])

    ''
  end

  # Termina em dois-pontos, também em negrito ou itálico: "*Site da seguradora:*".
  def anuncia?(antes) = antes.delete('*_').rstrip.end_with?(':')

  # #4184: onde começa a linha em que só há a citação da busca, com ou sem marcador de lista. Senão, nil.
  def linha_da_citacao(saida, inicio, depois)
    linha = inicio.zero? ? 0 : (saida.rindex("\n", inicio - 1) || -1) + 1
    antes = saida[linha...inicio].strip
    linha if (antes.empty? || marcador?(antes)) && fim_da_linha?(saida, depois)
  end

  # "-", "•", "1." ou "1)".
  def marcador?(texto)
    numero = texto.delete_suffix('.').delete_suffix(')')
    MARCADORES.include?(texto) || (numero != texto && numero.present? && numero.each_char.all? { |letra| letra.between?('0', '9') })
  end

  # A frase de cima anuncia a citação com dois-pontos, ou não há mais nada na resposta: o endereço fica. Na lista, a frase vem antes
  # dos outros endereços.
  def e_a_resposta?(saida, linha, depois)
    antes = saida[0...linha].lines
    antes.pop while antes.any? && (antes.last.blank? || so_a_citacao?(antes.last))
    antes.any? ? anuncia?(antes.last) : saida[depois..].to_s.partition("\n").last.blank?
  end

  def so_a_citacao?(linha)
    primeiro, resto = linha.strip.split(' ', 2)
    texto = marcador?(primeiro) ? resto.to_s : linha.strip
    fecha = texto.rindex('))')
    texto.start_with?('([') && fecha.present? && fim_da_linha?(texto, fecha + 2)
  end

  # Tira a linha e a quebra que a separa do resto. -> de onde a procura segue.
  def sem_a_linha(saida, inicio, depois)
    inicio -= 1 while inicio.positive? && saida[inicio - 1].blank?
    fim = saida.index("\n", depois) || saida.length
    fim += 1 while inicio.zero? && fim < saida.length && saida[fim].blank?
    saida[inicio...fim] = ''
    inicio
  end

  # Depois de `depois`, até a quebra de linha, só espaço ou pontuação final.
  def fim_da_linha?(saida, depois)
    resto = saida[depois..].to_s.split("\n", 2).first.to_s
    resto.each_char.all? { |caractere| caractere.blank? || PONTUACAO_FINAL.include?(caractere) }
  end

  # O link em markdown (`abre`..`fecha`) embrulhado num par de parênteses: `([site](url))`.
  def citacao?(saida, abre, fecha)
    abre.to_i.positive? && saida[abre - 1] == '(' && saida[fecha + 1] == ')'
  end

  # `(https://...)` -> `https://...`, só quando o par de parênteses guarda o endereço e nada mais, solto entre espaços
  # ou pontuação. Fica como veio: depois de `]` (o markdown incompleto que `sem_markdown` pulou), colado em palavra
  # (`site(https://...)texto`) e o endereço com parêntese no caminho, que não dá para separar do par de fora.
  def sem_parenteses(texto)
    saida = texto.dup
    desde = 0
    while (abre = saida.index('(http', desde))
      fecha = saida.index(')', abre)
      break unless fecha

      dentro = saida[(abre + 1)...fecha]
      if so_o_endereco?(saida, abre, fecha, dentro)
        saida[abre..fecha] = dentro
        desde = abre + dentro.length
      else
        desde = abre + 1
      end
    end
    saida
  end

  # `[texto](https://...)` -> `https://...`. O `[texto]` some; o `(` e o `)` que embrulham o endereço também.
  def sem_markdown(texto)
    saida = texto.dup
    desde = 0
    while (meio = saida.index('](http', desde))
      abre, fecha = link_em(saida, meio)
      unless abre
        desde = meio + 1
        next
      end

      url = saida[(meio + 2)...fecha]
      saida[abre..fecha] = url
      desde = abre + url.length
    end
    saida
  end

  # Onde começa (`[`) e termina (`)`) o link em markdown cujo `](` está em `meio`, ou nil. O `[` fica na mesma linha e
  # o endereço não tem espaço nem quebra: um `[` solto lá atrás não engole o texto até o link.
  def link_em(saida, meio)
    abre = saida.rindex('[', meio)
    fecha = saida.index(')', meio)
    return unless abre && fecha
    return if saida[abre...meio].include?("\n") || saida[(meio + 2)...fecha].split.size != 1

    [abre, fecha]
  end

  def so_o_endereco?(saida, abre, fecha, dentro)
    return false if dentro.split.size != 1 || dentro.include?('(')

    (abre.zero? || ANTES_DO_PAR.include?(saida[abre - 1])) && (fecha + 1 == saida.length || DEPOIS_DO_PAR.include?(saida[fecha + 1]))
  end

  def limpar_url(achado)
    url = achado.dup
    cola = +''
    cola.prepend(url.slice!(-1)) until url.empty? || PONTUACAO_FINAL.exclude?(url[-1])
    "#{sem_a_marca(url)}#{cola}"
  rescue URI::InvalidURIError
    achado
  end

  def sem_a_marca(url)
    uri = URI.parse(url)
    pares = uri.query.to_s.split('&')
    restante = pares.reject { |par| marca?(par) }
    return url if restante.size == pares.size

    uri.query = restante.empty? ? nil : restante.join('&')
    uri.to_s
  end

  def da_busca?(url)
    sem_a_marca(url) != url
  rescue URI::InvalidURIError
    false
  end

  def marca?(par)
    chave, valor = par.split('=', 2)
    chave == PARAMETRO && valor == VALOR
  end
end
