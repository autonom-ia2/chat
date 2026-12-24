# Um pedaço de JSON Schema numa linha só, para o modelo montar o corpo (#4082): `{valor*: inteiro, unidade*: "minutos"|"horas"}`.
# O `*` marca o obrigatório; a referência sai pelo nome, e `citadas` diz quais nomes apareceram.
class Autonomia::Guide::Formatos::FormaCurta
  TIPOS = { 'string' => 'string', 'integer' => 'inteiro', 'number' => 'número', 'boolean' => 'bool', 'null' => 'null',
            'object' => '{...}', 'array' => '[...]' }.freeze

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
    valores = regra.key?('const') ? [regra['const']] : regra['enum']
    valores&.map(&:to_json)&.join('|')
  end

  def aberta(regra)
    return "[#{de(regra['items'])}]" if regra['items']
    return objeto(regra) if regra['properties']

    Array(regra['type']).map { |tipo| TIPOS.fetch(tipo) }.join('|')
  end

  # A definição que é um valor solto (um id, um inteiro) ou a lista de outra sai direto; as outras, pelo nome.
  def referencia(nome)
    regra = @definicoes.fetch(nome)
    return de(regra) if regra.dig('items', '$ref') || !regra.keys.intersect?(%w[properties items oneOf anyOf not])

    @citadas << nome
    nome
  end
end
