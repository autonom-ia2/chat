# O mesmo esquema, com o erro só do ramo que o dado escolheu (#4082). O passo da automação é um `oneOf` de 31 tipos, e a
# conferência explicava o erro pelos 31: 174 linhas, com a que importava depois do corte. Aqui, o `oneOf` em que um campo
# fixo separa os ramos (`tipo`, `de`, `quem`) vira "o campo é um destes; se é este, vale este ramo". Aceita e recusa o mesmo.
module Autonomia::Guide::Formatos::SoORamoEscolhido
  module_function

  def de(esquema)
    case esquema
    when Hash
      refeito = esquema.transform_values { |valor| de(valor) }
      campo = campo_que_separa(esquema['oneOf'])
      campo ? refeito.except('oneOf').merge('allOf' => [*refeito['allOf'], *escolha(campo, refeito['oneOf'])]) : refeito
    when Array then esquema.map { |valor| de(valor) }
    else esquema
    end
  end

  # O campo obrigatório que todo ramo fixa, cada um num valor diferente. Nil quando não há.
  def campo_que_separa(ramos)
    return if ramos.nil?

    ramos.map { |ramo| fixos(ramo) }.reduce(:&).find { |campo| ramos.map { |ramo| valor(ramo, campo) }.uniq.size == ramos.size }
  end

  def fixos(ramo)
    ramo['properties'].to_h.select { |_nome, regra| regra.is_a?(Hash) && regra.key?('const') }.keys & Array(ramo['required'])
  end

  def escolha(campo, ramos)
    [{ 'type' => 'object', 'required' => [campo], 'properties' => { campo => { 'enum' => ramos.map { |ramo| valor(ramo, campo) } } } },
     *ramos.map { |ramo| { 'if' => quando(campo, valor(ramo, campo)), 'then' => ramo } }]
  end

  def quando(campo, valor) = { 'type' => 'object', 'required' => [campo], 'properties' => { campo => { 'const' => valor } } }

  def valor(ramo, campo) = ramo.dig('properties', campo, 'const')
end
