# A descrição do bem sem a placa, para o que vai ao modelo (Carteira::SegurosParaOAgente). A leitura do PDF guarda a placa
# dentro do bem de propósito (Carteira::Leitor::Campos). Lida pelo modelo, ela era comparada com a placa que o cliente
# errou antes de se confirmar, e ele concluía que era outro carro.
#
# Sai a placa guardada na apólice, escrita de qualquer jeito ("ABC1D23", "ABC-1D23", "ABC 1D23/SP"), e a que se reconhece
# pela forma: a do Mercosul (ABC1D23) em qualquer lugar; a antiga (ABC1234) só depois da palavra "placa", porque solta ela se
# confunde com o nome de um modelo. Sem placa, a descrição volta como está.
class Carteira::BemSemPlaca
  ROTULO = 'PLACA'.freeze
  SEPARADORES = ['', '-', ' ', ' - ', '.'].freeze
  LETRAS = 'A-Z'.freeze
  DIGITOS = '0-9'.freeze
  FORA_DA_PALAVRA = '^A-Z0-9'.freeze

  def initialize(apolice)
    @bem = apolice.bem.to_s
    @guardada = apolice.placa.presence
  end

  # As placas deste bem: a guardada e as escritas na descrição.
  def placas
    @placas ||= [@guardada, *escritas].compact.uniq
  end

  def texto
    limpo = placas.product(SEPARADORES).reduce(@bem) { |texto, (placa, sinal)| sem(texto, "#{placa.first(3)}#{sinal}#{placa.last(4)}") }
    return @bem.presence if limpo == @bem

    limpo.split.reject { |palavra| maiusculas(palavra).delete(FORA_DA_PALAVRA).empty? }.join(' ').presence
  end

  private

  def escritas
    palavras = maiusculas(@bem).tr(FORA_DA_PALAVRA, ' ').split
    palavras.each_index.flat_map do |posicao|
      rotulada = posicao.positive? && palavras[posicao - 1] == ROTULO
      [palavras[posicao], palavras[posicao, 2].join].select { |valor| mercosul?(valor) || (rotulada && antiga?(valor)) }
    end
  end

  # Tira a forma escrita, com o "placa:" que vier antes, onde ela não é pedaço de outra palavra.
  def sem(texto, forma)
    inicio = 0
    while (posicao = maiusculas(texto).index(forma, inicio))
      fim = posicao + forma.length
      if inteira?(texto, posicao, fim)
        antes = sem_rotulo(texto[0...posicao])
        texto = "#{antes} #{texto[fim..]}"
        inicio = antes.length
      else
        inicio = fim
      end
    end
    texto
  end

  def inteira?(texto, posicao, fim)
    vizinhos = [posicao.zero? ? '' : texto[posicao - 1], texto[fim].to_s]
    vizinhos.all? { |letra| maiusculas(letra).delete(FORA_DA_PALAVRA).empty? }
  end

  def sem_rotulo(antes)
    ate_o_rotulo = antes.rstrip.delete_suffix(':').rstrip
    return antes unless maiusculas(ate_o_rotulo).end_with?(ROTULO)

    inteira?(ate_o_rotulo, ate_o_rotulo.length - ROTULO.length, ate_o_rotulo.length) ? ate_o_rotulo[0...-ROTULO.length] : antes
  end

  # Só o alfabeto sem acento: a troca não muda o tamanho do texto, e as posições valem nos dois.
  def maiusculas(texto)
    texto.upcase(:ascii)
  end

  def mercosul?(valor)
    valor.length == 7 && so?(valor[0, 3], LETRAS) && so?(valor[3], DIGITOS) && so?(valor[4], LETRAS) && so?(valor[5, 2], DIGITOS)
  end

  def antiga?(valor)
    valor.length == 7 && so?(valor[0, 3], LETRAS) && so?(valor[3, 4], DIGITOS)
  end

  def so?(texto, conjunto)
    texto.delete(conjunto).empty?
  end
end
