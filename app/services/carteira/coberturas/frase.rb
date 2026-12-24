# A frase inteira em volta de um trecho do texto da apólice (#4184; Carteira::Coberturas::Procura). O modelo copia "estão cobertos os
# danos ao motor", e a página diz "Não estão cobertos os danos ao motor, exceto...": o começo e o fim da frase mudam a resposta, e quem
# os traz é o código, do próprio texto. Nada é interpretado: a frase vai de um ponto final a outro, até MARGEM caracteres para cada lado.
class Carteira::Coberturas::Frase
  MARGEM = 300
  PONTOS = %w[. ! ?].freeze
  DEPOIS_DO_PONTO = '"”’)»'.freeze
  DIGITOS = '0-9'.freeze
  # "art.", "Cia." e "15.1." não terminam a frase.
  LETRAS_DA_ABREVIACAO = 3

  def initialize(texto)
    @palavras = texto.split
    soma = 0
    @cortes = @palavras.map { |palavra| [soma, soma += letras(palavra).length] }
  end

  # lugares: onde o trecho começa na página, contando só as letras e os números. tamanho: quantos ele tem. -> o trecho com o resto da
  # frase. Achado em mais de um lugar, vale o que já começa a frase.
  def inteira(trecho, lugares, tamanho)
    de_cada = lugares.map { |lugar| em_volta(lugar, lugar + tamanho) }
    antes, dentro, depois, no_corte = de_cada.find { |achada| achada.first.empty? } || de_cada.first
    [*antes, *(no_corte ? com_o_ponto(trecho.strip, dentro.last) : dentro), *depois].join(' ')
  end

  private

  # -> [as palavras de antes, as do trecho, as de depois, o trecho começa e termina em palavra inteira?]
  def em_volta(inicio, fim)
    primeira = @cortes.index { |_, ate| ate > inicio }
    ultima = @cortes.index { |_, ate| ate >= fim }
    [antes(primeira), @palavras[primeira..ultima], depois(ultima), @cortes[primeira].first == inicio && @cortes[ultima].last == fim]
  end

  # A vírgula ou o ponto que a página tem depois do trecho. ultima: a última palavra dele na página.
  def com_o_ponto(trecho, ultima)
    pontuacao = ultima.chars.reverse.take_while { |letra| letras(letra).empty? }.reverse.join
    trecho.end_with?(pontuacao) ? trecho : trecho + pontuacao
  end

  def antes(primeira)
    que_cabem(@palavras.first(primeira).reverse.take_while { |palavra| !termina?(palavra) }).reverse
  end

  def depois(ultima)
    return [] if termina?(@palavras[ultima])

    seguintes = @palavras.drop(ultima + 1)
    fim = seguintes.index { |palavra| termina?(palavra) }
    que_cabem(fim ? seguintes.first(fim + 1) : seguintes)
  end

  def que_cabem(palavras)
    tamanho = 0
    palavras.take_while { |palavra| (tamanho += palavra.length + 1) <= MARGEM }
  end

  def termina?(palavra)
    sem_aspas = palavra.chars.reverse.drop_while { |letra| DEPOIS_DO_PONTO.include?(letra) }
    PONTOS.include?(sem_aspas.first) && letras(palavra).delete(DIGITOS).length > LETRAS_DA_ABREVIACAO
  end

  def letras(texto) = Carteira::Chave.seguradora(texto)
end
