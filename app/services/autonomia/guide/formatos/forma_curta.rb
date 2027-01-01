# Um pedaço de JSON Schema numa linha só, para o modelo montar o corpo (#4082): `{valor*: inteiro, unidade*: minutos|horas}`.
# O `*` marca o obrigatório; a referência sai pelo nome, e `citadas` diz quais nomes apareceram.
class Autonomia::Guide::Formatos::FormaCurta
  TIPOS = { 'string' => 'string', 'integer' => 'inteiro', 'number' => 'número', 'boolean' => 'bool', 'null' => 'null',
            'object' => '{...}', 'array' => '[...]' }.freeze

  MAX_FAIXA = 365

  attr_reader :citadas

  def initialize(definicoes)
    @definicoes = definicoes
    @citadas = Set.new
  end

  def de(regra)
    opcoes = regra['oneOf'] || regra['anyOf']
    return referencia(regra['$ref'].split('/').last) if regra['$ref']
    return opcoes.map { |opcao| de(opcao) }.uniq.join(' ou ') if opcoes

    fechada(regra) || aberta(regra)
  end

  # As chaves do objeto, menos as que quem chama já disse.
  def objeto(regra, menos: [])
    obrigatorias = Array(regra['required'])
    chaves = regra['properties'].except(*menos).map { |nome, valor| "#{nome}#{'*' if obrigatorias.include?(nome)}: #{de(valor)}" }
    "{#{chaves.join(', ')}}"
  end

  private

  def fechada(regra)
    regra.key?('const') ? regra['const'].to_json : regra['enum']&.join('|')
  end

  def aberta(regra)
    return lista(regra) if regra['items']
    return objeto(regra) if regra['properties']

    return 'AAAA-MM-DD' if regra['format'] == 'date'

    "#{Array(regra['type']).map { |tipo| TIPOS.fetch(tipo) }.join('|')}#{faixa(regra)}"
  end

  # Um item é o que se espera de uma lista; a que pede mais diz quantos, senão o corpo com um só volta recusado.
  def lista(regra)
    quantos = "#{regra.values_at('minItems', 'maxItems').compact.join(' a ')} itens: " if regra['minItems'].to_i > 1
    "[#{quantos}#{de(regra['items'])}]"
  end

  # A faixa pequena diz o que o número é (a hora, o dia do mês); o teto grande só pega erro de digitação.
  def faixa(regra) = (" #{regra['minimum']}-#{regra['maximum']}" if regra['maximum'].to_i.between?(1, MAX_FAIXA))

  # A definição que é um valor solto (um id, um inteiro) ou a lista de outra sai direto; as outras, pelo nome.
  def referencia(nome)
    regra = @definicoes.fetch(nome)
    return de(regra) if regra.dig('items', '$ref') || !regra.keys.intersect?(%w[properties items oneOf anyOf not])

    @citadas << nome
    nome
  end
end
