# O SEGURADO da cotação do Seguro Auto Justos (#3273): consulta o CPF na Justos e monta o `insured` do corpo v2 da
# cotação (`chamadas-testadas.md`, passo 5). Serve também para o condutor principal (`main_driver`).
#
# Nome, nascimento e sexo achados pelo CPF vão DIRETO para o corpo, no servidor (LGPD): o retorno ao modelo nunca os
# traz, nem na `Falta`, que diz só os NOMES dos campos que faltaram (R4). Prioridade: o que a Justos achou; o que o
# cliente digitou (repassado pelo modelo quando a ferramenta pediu) só preenche o que faltou. CPF que a Justos não acha
# é "nada achado" (R-P17): falta tudo, e o digitado completa.
#
# A Justos dá o nascimento em dd/mm/aaaa (o `Recortes` já o lê como Date) e a cotação exige aaaa-mm-dd (sem a
# conversão, 400 `invalid_birth_date`). A idade sai na data `hoje` (a da conta) e decide o `under_24`.
module Autonomia::Agents::Tools::Native::SeguroAuto::Segurado
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem
  Codigos = Autonomia::Seguradoras::Justos::Codigos

  SEXOS = %w[M F].freeze
  CAMPOS = %w[nome data_nascimento sexo].freeze
  NOMES_DOS_CAMPOS = { 'nome' => 'nome completo', 'data_nascimento' => 'data de nascimento (AAAA-MM-DD)',
                       'sexo' => 'sexo como está no documento (M ou F)' }.freeze

  module_function

  # -> [insured, idade, nil] ou [nil, nil, Falta('dados_do_segurado')]. `digitados`: { 'nome', 'data_nascimento',
  # 'sexo' } (chaves em texto; ausente ou nil = o cliente não disse). `cep`: o CEP de residência.
  def montar(cliente:, cpf:, digitados:, cep:, hoje:)
    cpf = cpf.to_s.delete('^0-9')
    pessoa = completar(achado(cliente, cpf), digitados.to_h, hoje)
    faltando = CAMPOS.select { |campo| pessoa[campo].nil? }
    return [nil, nil, falta(faltando)] if faltando.any?

    nascimento = pessoa['data_nascimento']
    [insured(cpf, pessoa, cep), SeguroViagem::Faixas.idade_em(nascimento, hoje), nil]
  end

  def achado(cliente, cpf)
    cliente.pessoa(cpf)
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    raise unless e.codigo == Codigos::NAO_ENCONTRADO

    {}
  end

  # O achado vence; o digitado só entra no campo que a Justos deixou vazio.
  def completar(achado, digitados, hoje)
    { 'nome' => achado['nome'].presence || digitados['nome'].to_s.strip.presence,
      'data_nascimento' => achado['nascimento'] || data_digitada(digitados['data_nascimento'], hoje),
      'sexo' => achado['sexo'] || sexo_digitado(digitados['sexo']) }
  end

  # AAAA-MM-DD de verdade e não no futuro; outra coisa é como não ter dito.
  def data_digitada(texto, hoje)
    data = Date.iso8601(texto.to_s.strip)
    data <= hoje ? data : nil
  rescue Date::Error
    nil
  end

  def sexo_digitado(texto)
    sexo = texto.to_s.strip.upcase
    SEXOS.include?(sexo) ? sexo : nil
  end

  def insured(cpf, pessoa, cep)
    { 'cpf_cnpj' => cpf, 'legal_name' => pessoa['nome'], 'social_name' => '', 'gender' => pessoa['sexo'],
      'birth_date' => pessoa['data_nascimento'].iso8601, 'cep' => cep.to_s.delete('^0-9') }
  end

  def falta(faltando)
    nomes = faltando.map { |campo| NOMES_DOS_CAMPOS.fetch(campo) }.join(', ')
    texto = "A Justos não achou pelo CPF: #{nomes}. Peça ao cliente só isso, sem dizer o que foi achado, e chame de " \
            "novo com #{faltando.map { |campo| "`#{campo}`" }.join(', ')}."
    SeguroAuto::Falta.new(codigo: 'dados_do_segurado', texto: texto, faltando: faltando)
  end
end
