# A frase inteira em volta de um trecho do texto da apólice (#4184; Carteira::Coberturas::Procura). O modelo copia "estão cobertos os
# danos ao motor", e a página diz "Não estão cobertos os danos ao motor, exceto...": o começo e o fim da frase mudam a resposta, e quem
# os traz é o código, do próprio texto. Nada é interpretado: a frase vai de um ponto final a outro, até LONGE caracteres para cada lado. Sem
# ponto nesse espaço (a tabela das coberturas), vão as palavras em volta, até MARGEM.
class Carteira::Coberturas::Frase
  MARGEM = 300
  # Quando os trechos não cabem todos na resposta: a tabela em volta encolhe, e a frase continua inteira.
  MARGEM_CURTA = 100
  LONGE = 750
  # Em mais frases que isto, o trecho é vago demais para responder.
  FRASES = 3
  # O que costuma caber na resposta ao agente (Carteira::SegurosParaOAgente#espaco_dos_trechos).
  JUNTAS = 3_010
  PONTOS = %w[. ! ?].freeze
  DEPOIS_DO_PONTO = '"”’)»'.freeze
  DIGITOS = '0-9'.freeze
  # O que muda a regra e não é letra nem número: "até 25 anos" escrito "≤ 25".
  SINAIS = '<>≤≥=+±%'.freeze
  # "art.", "Cia." e "15.1." não terminam a frase.
  LETRAS_DA_ABREVIACAO = 3

  def initialize(texto)
    @palavras = texto.split
    soma = 0
    @cortes = @palavras.map { |palavra| [soma, soma += letras(palavra).length] }
  end

  # lugares: onde o trecho começa na página, contando só as letras e os números. tamanho: quantos ele tem. -> o trecho com o resto da
  # frase. Achado em mais de uma frase ("Cobre danos ao motor por colisão. Não cobre danos ao motor por enchente."), vão todas: qual delas
  # responde depende da pergunta. Na mesma tabela, os lugares que se encostam são um só. nil quando são muitas.
  def inteira(trecho, lugares, tamanho, margem: MARGEM)
    @margem = margem
    janelas = lugares.map { |lugar| janela(lugar, lugar + tamanho) }
    frases = juntas(janelas).map { |uma| escrita(trecho, *uma) }.uniq { |frase| self.class.sem_hifen(frase) }
    frases.join(' ') if frases.size <= FRASES && frases.sum(&:length) <= JUNTAS
  end

  # O que a página traz de um lugar a outro, em palavras inteiras.
  def da_pagina(inicio, fim)
    primeira = @cortes.index { |_, ate| ate > inicio }
    ultima = @cortes.index { |_, ate| ate >= fim }
    @palavras[primeira..ultima].join(' ')
  end

  # O hífen e o espaço que mudam de uma cópia para a outra não fazem outra frase; o resto ("<", "≤", "1.500"), sim.
  def self.sem_hifen(texto) = texto.downcase.split.join.delete('-')

  private

  # -> [da palavra, até a palavra, onde está o trecho dentro delas]. Sem o último: ele começa ou termina no meio de uma palavra.
  def janela(inicio, fim)
    primeira = @cortes.index { |_, ate| ate > inicio }
    ultima = @cortes.index { |_, ate| ate >= fim }
    no_corte = @cortes[primeira].first == inicio && @cortes[ultima].last == fim
    [primeira - antes(primeira), ultima + depois(ultima), (primeira..ultima if no_corte)]
  end

  # As que se encostam viram uma, com as palavras da página. O ponto final entre elas as separa.
  def juntas(janelas)
    janelas.each_with_object([]) do |(de, ate, trecho), feitas|
      next feitas << [de, ate, trecho] if feitas.empty? || !encosta?(feitas.last[1], de)

      feitas << [feitas.last[0], [feitas.pop[1], ate].max, nil]
    end
  end

  def encosta?(fim, comeco) = comeco <= fim || (comeco == fim + 1 && !termina?(@palavras[fim]))

  # O trecho vai como o modelo o copiou, sem o hífen da quebra de linha. Copiou outro sinal ("≥" por "≤"): vai o da página.
  def escrita(trecho, comeca, termina, dentro)
    return @palavras[comeca..termina].join(' ') if dentro.nil? || sinais(trecho) != sinais(@palavras[dentro].join)

    [*@palavras[comeca...dentro.first], com_o_ponto(trecho.strip, @palavras[dentro.last]), *@palavras[(dentro.last + 1)..termina]].join(' ')
  end

  # A vírgula ou o ponto que a página tem depois do trecho. ultima: a última palavra dele na página.
  def com_o_ponto(trecho, ultima)
    pontuacao = ultima.chars.reverse.take_while { |letra| letras(letra).empty? }.reverse.join
    trecho.end_with?(pontuacao) ? trecho : trecho + pontuacao
  end

  # Quantas palavras vão antes e depois do trecho.
  def antes(primeira)
    anteriores = @palavras.first(primeira).reverse
    fim = anteriores.index { |palavra| termina?(palavra) }
    quantas_cabem(anteriores.first(fim || primeira), tem_ponto: fim)
  end

  def depois(ultima)
    return 0 if termina?(@palavras[ultima])

    seguintes = @palavras.drop(ultima + 1)
    fim = seguintes.index { |palavra| termina?(palavra) }
    quantas_cabem(fim ? seguintes.first(fim + 1) : seguintes, tem_ponto: fim)
  end

  def quantas_cabem(palavras, tem_ponto:)
    margem = tem_ponto && palavras.sum { |palavra| palavra.length + 1 } <= LONGE ? LONGE : @margem
    tamanho = 0
    palavras.take_while { |palavra| (tamanho += palavra.length + 1) <= margem }.size
  end

  def termina?(palavra)
    sem_aspas = palavra.chars.reverse.drop_while { |letra| DEPOIS_DO_PONTO.include?(letra) }
    PONTOS.include?(sem_aspas.first) && letras(palavra).delete(DIGITOS).length > LETRAS_DA_ABREVIACAO
  end

  def sinais(texto) = texto.chars.select { |letra| SINAIS.include?(letra) }

  def letras(texto) = Carteira::Chave.seguradora(texto)
end
