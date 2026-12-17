# O QUE O MODELO CITOU ESTÁ MESMO NO DOCUMENTO? (#3967) A frase, com a página certa, e os números dela, sem IA. Fora da `Conferencia` só
# pelo tamanho.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::NoTexto
  DINHEIRO = %w[percentual valor].freeze
  # Menos letras que isto casaria com qualquer página.
  MINIMO_DO_TRECHO = 15
  NO_NUMERO = '0123456789.,'.freeze
  MAIOR_NUMERO = 20
  # O número que fecha a frase e o que abre a seguinte continuam dois: em "Lei 14.133/2021. 22. Do foro", o 22 é o da cláusula seguinte.
  # Sem o ponto, "1 200 dias" é um número só: o trecho "200 dias" não confere.
  ENTRE_NUMEROS = '|'.freeze
  # Sem acento, como o texto em que são procurados.
  MESES = %w[janeiro fevereiro marco abril maio junho julho agosto setembro outubro novembro dezembro].freeze

  def initialize(arquivos)
    @arquivos = arquivos
  end

  # -> [arquivo, página] em que o trecho está, começando pela página que o modelo disse; nil quando não está em nenhuma.
  def onde(item)
    trecho = comparavel(item['trecho']).delete_suffix('.')
    return if trecho.length < MINIMO_DO_TRECHO

    dita = [item['arquivo'].to_i - 1, item['pagina'].to_i - 1]
    achada = textos.key?(dita) && tem?(textos[dita], trecho) ? dita : textos.find { |_onde, texto| tem?(texto, trecho) }&.first
    achada && [@arquivos[achada.first], achada.last + 1]
  end

  def conferido?(item)
    arquivo, pagina = onde(item)
    !pagina.nil? && escrito?(item, item['trecho']) && escrito?(item, arquivo.paginas[pagina - 1])
  end

  # O percentual e o valor estão escritos no texto, cada um como o que é? Em "5% em 10 dias", 10 não é percentual nem reais. Vale na
  # frase que o modelo citou e na página: ele pode copiar "0,5%" como "0, 5%". Com o espaço, o número vale só se for o mesmo lido junto e
  # separado: "cláusula 1, 5% do valor" não diz se é 1,5% ou 5%, e o cliente confirma.
  def escrito?(item, texto)
    frase = texto.to_s.downcase.squish
    [frase, sem_espaco_no_numero(frase)].map { |leitura| numeros(leitura) }.all? do |escritos|
      DINHEIRO.all? { |campo| item[campo].nil? || escritos[campo].include?(item[campo].to_f) }
    end
  end

  # A frase traz a quantidade do prazo? "1 200 dias" é 1200, não 200; "2021. 22." são dois.
  def quantidade?(item)
    numeros_da_frase(item['trecho']).include?(item['quantidade'])
  end

  def numeros_da_frase(frase)
    emenda = false
    frase.to_s.split.each_with_object([]) do |palavra, numeros|
      partes = palavra.tr('^0-9', ' ').split
      numeros[-1] += partes.shift if emenda && palavra.first.between?('0', '9') && partes.any?
      numeros.concat(partes)
      emenda = palavra.last.to_s.between?('0', '9')
    end.map(&:to_i)
  end

  # O valor está escrito em reais em alguma página? Sem valor, não há o que conferir.
  def em_reais?(valor)
    valor.nil? || @arquivos.any? { |arquivo| arquivo.paginas.any? { |pagina| numeros(pagina.downcase.squish)['valor'].include?(valor.to_f) } }
  end

  # A data AAAA-MM-DD está escrita em alguma página, em número (31/01/2026, 31.1.26) ou por extenso (31 de janeiro de 2026)?
  def data?(texto)
    data = Date.iso8601(texto.to_s.first(10))
    mes = [data.month.to_s, format('%02d', data.month), MESES[data.month - 1]]
    ano = [data.year.to_s, data.strftime('%y')]
    palavras.any? do |pagina|
      pagina.each_cons(3).any? { |dia, do_mes, do_ano| dia.to_i == data.day && mes.include?(do_mes) && ano.include?(do_ano) }
    end
  rescue Date::Error
    false
  end

  private

  # As palavras de cada página, sem acento, pontuação nem o "de" das datas.
  def palavras
    @palavras ||= @arquivos.flat_map(&:paginas).map { |pagina| sem_acento(pagina).tr('^a-z0-9', ' ').split - ['de'] }
  end

  def sem_acento(texto)
    I18n.transliterate(texto.to_s).downcase
  end

  # O trecho que começa ou acaba no meio de um número é outro número: "será de 1" não está em "será de 10%", nem "5% do" em "0,5% do".
  def tem?(texto, trecho)
    inicio = texto.index(trecho)
    while inicio
      fim = inicio + trecho.length
      return true unless numero_cortado?(texto, inicio) || numero_cortado?(texto, fim)

      inicio = texto.index(trecho, inicio + 1)
    end
    false
  end

  def numero_cortado?(texto, corte)
    antes = texto[[corte - MAIOR_NUMERO, 0].max...corte].reverse
    [antes, texto[corte, MAIOR_NUMERO]].all? do |lado|
      lado.each_char.take_while { |letra| NO_NUMERO.include?(letra) }.any? { |letra| ',.'.exclude?(letra) }
    end
  end

  # -> os números da frase: com "%" ou "por cento" é percentual; com "R$" ou "reais", dinheiro. O "1,00" solto não é nenhum dos dois.
  def numeros(frase)
    frase = frase.gsub('por cento', '%').gsub(' %', '%').gsub('%', '% ')
    frase = frase.gsub('r$', ' $').gsub('$ ', '$').gsub(' reais', '$ ')
    escritos = frase.tr('^0-9.,%$', ' ').split.group_by { |numero| numero.include?('%') ? 'percentual' : 'valor' }
    { 'percentual' => escritos['percentual'].to_a.map { |numero| em_reais(numero) },
      'valor' => escritos['valor'].to_a.select { |numero| numero.include?('$') }.map { |numero| em_reais(numero) } }
  end

  # "0, 5%" vira "0,5%": junta o espaço depois da vírgula ou do ponto, entre dois números.
  def sem_espaco_no_numero(frase)
    palavras = frase.split
    palavras.each_cons(2).with_object(+palavras.first.to_s) do |(antes, depois), junta|
      colado = antes.end_with?(',', '.') && antes[-2].to_s.between?('0', '9') && depois[0].between?('0', '9')
      junta << (colado ? depois : " #{depois}")
    end
  end

  # "1.234,50", "2.500" e "2.5": o ponto separa milhar quando há vírgula ou três números depois dele.
  def em_reais(numero)
    numero = numero.delete('%$').delete_suffix('.').delete_suffix(',')
    milhar = numero.include?(',') || numero.split('.').last.to_s.length == 3
    (milhar ? numero.delete('.').tr(',', '.') : numero).to_f
  end

  def textos
    @textos ||= @arquivos.each_with_index.flat_map do |arquivo, indice|
      arquivo.paginas.each_with_index.map { |texto, pagina| [[indice, pagina], comparavel(texto)] }
    end.to_h
  end

  # Letras, números, a vírgula ou o ponto deles e o "%" ("1,0%" não é "10%"), sem acento: a quebra de linha e o hífen do PDF não contam.
  def comparavel(texto)
    palavras = texto.to_s.unicode_normalize(:nfd).downcase.split
    palavras.each_with_index.map do |palavra, indice|
      junto = palavra.delete('^a-z0-9.,%')
      fim_de_frase?(palavra) && numero?(palavras[indice + 1].to_s.first) ? junto + ENTRE_NUMEROS : junto
    end.join
  end

  def fim_de_frase?(palavra)
    palavra.end_with?('.') && numero?(palavra.delete_suffix('.').last)
  end

  def numero?(letra)
    letra.present? && NO_NUMERO.include?(letra)
  end
end
