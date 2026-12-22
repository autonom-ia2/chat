# A descrição do bem sem a placa, para o que vai ao modelo (Carteira::SegurosParaOAgente). A leitura do PDF guarda a placa
# dentro do bem de propósito (Carteira::Leitor::Campos). Lida pelo modelo, ela era comparada com a placa que o cliente
# errou antes de se confirmar, e ele concluía que era outro carro.
#
# Sai a placa guardada na apólice, com qualquer separador no meio ("ABC1D23", "ABC-1D23", "ABC 1 D 23/SP"), e a que se
# reconhece pela forma: a do Mercosul (ABC1D23, ABC-1D23) em qualquer lugar, e com espaço no meio só depois da palavra
# "placa" ("APT 1B02" é endereço); a antiga (ABC1234, ABC-1234) só depois de "placa", porque solta ela se confunde com o
# nome de um modelo, e nunca com espaço ("sem placa GOL 2024"). O trecho achado é o trecho tirado.
class Carteira::BemSemPlaca
  ROTULO = 'PLACA'.freeze
  TAMANHO = 7
  # Depois da terceira letra é onde se escreve o traço ou o espaço.
  MEIO = 2
  TRACOS = %w[- – —].freeze
  EM_VOLTA = " \t\n\u00A0-–—/|:;,.()[]".freeze
  LETRAS = 'A-Z'.freeze
  DIGITOS = '0-9'.freeze
  FORA_DA_PALAVRA = '^A-Z0-9'.freeze

  def initialize(apolice)
    @bem = apolice.bem.to_s
    @guardada = apolice.placa.presence
    # Só o alfabeto sem acento: a troca não muda o tamanho do texto, e as posições valem no original.
    @sinais = @bem.upcase(:ascii).chars.each_with_index.select { |letra, _| letra.delete(FORA_DA_PALAVRA).present? }
  end

  # As placas deste bem: a guardada e as escritas na descrição.
  def placas
    [@guardada, *achadas.pluck(:placa)].compact.uniq
  end

  def texto
    return @bem.presence if achadas.empty?

    inicio = 0
    partes = achadas.map do |achada|
      antes = @bem[inicio...achada[:de]]
      inicio = achada[:ate] + 1
      antes
    end
    [*partes, @bem[inicio..]].map { |parte| sem_sobra(parte) }.join(' ').strip.presence
  end

  private

  def achadas
    @achadas ||= (0..(@sinais.length - TAMANHO)).filter_map do |posicao|
      placa = junto(posicao, TAMANHO)
      next unless placa == @guardada || (inteiro?(posicao, TAMANHO) && pela_forma?(placa, posicao))

      { placa: placa, de: @sinais[rotulada?(posicao) ? posicao - ROTULO.length : posicao].last, ate: @sinais[posicao + TAMANHO - 1].last }
    end
  end

  def pela_forma?(valor, posicao)
    return false unless (cortes(posicao, TAMANHO) - [MEIO]).empty?

    junta = colados?(posicao + MEIO) || TRACOS.include?(@bem[(@sinais[posicao + MEIO].last + 1)...@sinais[posicao + MEIO + 1].last])
    mercosul?(valor) ? junta || rotulada?(posicao) : junta && antiga?(valor) && rotulada?(posicao)
  end

  def rotulada?(posicao)
    antes = posicao - ROTULO.length
    antes >= 0 && junto(antes, ROTULO.length) == ROTULO && cortes(antes, ROTULO.length).empty? && inteiro?(antes, ROTULO.length)
  end

  def junto(posicao, quantos)
    @sinais[posicao, quantos].map(&:first).join
  end

  # Onde há outro caractere entre dois sinais do trecho.
  def cortes(posicao, quantos)
    (0...(quantos - 1)).reject { |passo| colados?(posicao + passo) }
  end

  # O trecho não é pedaço de uma palavra maior.
  def inteiro?(posicao, quantos)
    !(posicao.positive? && colados?(posicao - 1)) && !colados?(posicao + quantos - 1)
  end

  def colados?(posicao)
    seguinte = @sinais[posicao + 1]
    seguinte.present? && seguinte.last == @sinais[posicao].last + 1
  end

  # Os separadores que ficavam em volta da placa.
  def sem_sobra(parte)
    letras = parte.chars.drop_while { |letra| EM_VOLTA.include?(letra) }
    letras.pop while letras.any? && EM_VOLTA.include?(letras.last)
    letras.join
  end

  def mercosul?(valor)
    so?(valor[0, 3], LETRAS) && so?(valor[3], DIGITOS) && so?(valor[4], LETRAS) && so?(valor[5, 2], DIGITOS)
  end

  def antiga?(valor)
    so?(valor[0, 3], LETRAS) && so?(valor[3, 4], DIGITOS)
  end

  def so?(texto, conjunto)
    texto.delete(conjunto).empty?
  end
end
