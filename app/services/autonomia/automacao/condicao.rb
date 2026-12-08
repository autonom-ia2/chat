# A condição de um "se", de um "esperar até" ou de um filtro do gatilho (#2414 F3). Estruturada, nunca texto:
# `{"campo": {"$valor": "conversa.status"}, "op": "igual", "valor": "resolved"}`, ou `todas`/`alguma` de outras.
#
# Valor ausente não é erro: "vazio" e "preenchido" respondem por ele. As comparações o tratam como texto vazio
# ("diferente" e "não contém" dão verdadeiro) e, para "maior" e "menor", dão falso. "Igual" com os dois lados
# números compara como número (10 é igual a "10.0"); senão, como texto. "Contém" numa lista (as etiquetas) procura o
# item; num texto (#3474), procura o pedaço, sem diferenciar maiúscula nem acento: "auto" está em "Seguro Automóvel".
class Autonomia::Automacao::Condicao
  OPERACOES = {
    'igual' => ->(atual, valor) { !atual.is_a?(Array) && igual?(atual, valor) },
    'diferente' => ->(atual, valor) { !OPERACOES['igual'].call(atual, valor) },
    'contem' => ->(atual, valor) { contem?(atual, valor) },
    'nao_contem' => ->(atual, valor) { !OPERACOES['contem'].call(atual, valor) },
    'vazio' => ->(atual, _valor) { atual.blank? },
    'preenchido' => ->(atual, _valor) { atual.present? },
    'maior' => ->(atual, valor) { comparar(atual, valor) { |esquerda, direita| esquerda > direita } },
    'menor' => ->(atual, valor) { comparar(atual, valor) { |esquerda, direita| esquerda < direita } }
  }.freeze

  # Os acentos soltos (letra + sinal) que sobram da decomposição de "é" em "e" + "´".
  ACENTOS = (0x300..0x36f)

  def self.igual?(atual, valor)
    esquerda = numero(atual)
    direita = numero(valor)
    esquerda && direita ? esquerda == direita : atual.to_s == valor.to_s
  end

  def self.contem?(atual, valor)
    return atual.map(&:to_s).include?(valor.to_s) if atual.is_a?(Array)
    return false if atual.to_s.empty? || valor.to_s.empty?

    comparavel(atual).include?(comparavel(valor))
  end

  # Minúsculas e sem acento, letra por letra (sem expressão regular).
  def self.comparavel(texto)
    texto.to_s.unicode_normalize(:nfd).downcase.each_char.reject { |letra| ACENTOS.cover?(letra.ord) }.join
  end

  def self.comparar(atual, valor)
    esquerda = numero(atual)
    direita = numero(valor)
    esquerda.nil? || direita.nil? ? false : yield(esquerda, direita)
  end

  def self.numero(valor)
    return valor if valor.is_a?(Numeric)

    BigDecimal(valor.to_s, exception: false)
  end

  # Os caminhos de valor que a condição lê, para o salvar conferir.
  def self.caminhos(condicao)
    return condicao.values_at('todas', 'alguma').compact.flatten.flat_map { |filha| caminhos(filha) } unless condicao.key?('campo')

    [condicao.dig('campo', '$valor')]
  end

  def initialize(condicao, valores)
    @condicao = condicao
    @valores = valores
  end

  # O ensaio (#3482) mostra qual condição passou, também dentro do grupo: a mesma forma da condição, com `passou` em cada
  # nó e as `filhas` nos grupos. Lê tudo (não para na primeira), para dizer de cada uma.
  def detalhe
    grupo = %w[todas alguma].find { |tipo| @condicao.key?(tipo) }
    return { passou: verdadeira? } unless grupo

    filhas = @condicao[grupo].map { |filha| self.class.new(filha, @valores).detalhe }
    { passou: grupo == 'todas' ? filhas.all? { |filha| filha[:passou] } : filhas.any? { |filha| filha[:passou] }, filhas: filhas }
  end

  def verdadeira?
    return @condicao['todas'].all? { |filha| self.class.new(filha, @valores).verdadeira? } if @condicao.key?('todas')
    return @condicao['alguma'].any? { |filha| self.class.new(filha, @valores).verdadeira? } if @condicao.key?('alguma')

    OPERACOES.fetch(@condicao['op']).call(@valores.ler(@condicao.dig('campo', '$valor')), @condicao['valor'])
  end
end
