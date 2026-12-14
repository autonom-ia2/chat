# O SEGURADO da cotação do Seguro Auto Justos (#3273): consulta o CPF na Justos e monta o `insured` do corpo v2 da
# cotação (`chamadas-testadas.md`, passo 5). Com `papel: :condutor_principal`, monta a pessoa do condutor principal: a
# `Falta` dele diz "do condutor principal" e usa os nomes do parâmetro dele (`condutor_principal.data_nascimento`),
# nunca os do segurado, para o modelo não pôr o nascimento de um no outro (o `under_24` e o preço sairiam errados).
# A forma do `main_driver` no corpo NÃO está provada em `chamadas-testadas.md`: quem a monta (T12) confere antes.
#
# Nome, nascimento e sexo achados pelo CPF vão DIRETO para o corpo, no servidor (LGPD): o retorno ao modelo nunca os
# traz, nem na `Falta`, que diz só os NOMES dos campos que faltaram (R4). Prioridade: o que a Justos achou; o que o
# cliente digitou (repassado pelo modelo quando a ferramenta pediu) só preenche o que faltou. CPF que a Justos não acha
# é "nada achado" (R-P17): falta tudo, e o digitado completa. CPF sem 11 dígitos, ou com os dígitos verificadores
# errados (um dígito trocado), nem vai à Justos: falta o CPF. Sem essa conta, o CPF errado voltaria 404, o modelo pediria
# nome, nascimento e sexo em vez do CPF, e a cotação seguiria com o CPF errado até a proposta recusada.
#
# A Justos dá o nascimento em dd/mm/aaaa (o `Recortes` já o lê como Date) e a cotação exige aaaa-mm-dd (sem a
# conversão, 400 `invalid_birth_date`). A idade sai na data `hoje` (a da conta) e decide o `under_24`.
module Autonomia::Agents::Tools::Native::SeguroAuto::Segurado
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem
  Codigos = Autonomia::Seguradoras::Justos::Codigos
  Cpf = Autonomia::FerramentasProntas::Fontes::Cpf

  SEXOS = %w[M F].freeze
  CPF_DIGITOS = 11
  CAMPOS = %w[nome data_nascimento sexo].freeze
  # O prefixo dos nomes de parâmetro em `faltando` e de quem é o dado, no texto ao modelo.
  PAPEIS = { segurado: { prefixo: '', de_quem: 'do segurado' },
             condutor_principal: { prefixo: 'condutor_principal.', de_quem: 'do condutor principal' } }.freeze
  # O que pedir ao cliente, em palavra de gente; o formato vai só junto do nome do parâmetro (`FORMATOS`), para o modelo
  # não repetir "AAAA-MM-DD" ou "M ou F" na pergunta ao cliente leigo.
  NOMES_DOS_CAMPOS = { 'nome' => 'nome completo', 'data_nascimento' => 'data de nascimento', 'sexo' => 'sexo' }.freeze
  FORMATOS = { 'nome' => '', 'data_nascimento' => ' em AAAA-MM-DD', 'sexo' => ' como M ou F, como está no documento' }.freeze
  FORMATO_DA_DATA = '%Y-%m-%d'.freeze

  module_function

  # -> [insured, idade, nil] ou [nil, nil, Falta]. `digitados`: { 'nome', 'data_nascimento', 'sexo' } da MESMA pessoa
  # do `papel` (chaves em texto; ausente ou nil = o cliente não disse). `cep`: o CEP de residência (nil = sem `cep` no
  # hash, como no condutor). `papel`: uma chave de `PAPEIS`.
  def montar(cliente:, cpf:, digitados:, cep:, hoje:, papel: :segurado) # rubocop:disable Metrics/ParameterLists
    papel = PAPEIS.fetch(papel)
    cpf = cpf.to_s.delete('^0-9')
    return [nil, nil, falta_do_cpf(papel)] unless cpf_valido?(cpf)

    pessoa = completar(achado(cliente, cpf), digitados.to_h, hoje)
    faltando = CAMPOS.select { |campo| pessoa[campo].nil? }
    return [nil, nil, falta(faltando, papel)] if faltando.any?

    nascimento = pessoa['data_nascimento']
    [insured(cpf, pessoa, cep), SeguroViagem::Faixas.idade_em(nascimento, hoje), nil]
  end

  # O tamanho vem antes: `Cpf.valido?` faz a conta só sobre os 11 primeiros dígitos e aceitaria um 12º a mais.
  def cpf_valido?(cpf)
    cpf.length == CPF_DIGITOS && Cpf.valido?(cpf)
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

  # AAAA-MM-DD de verdade e não no futuro; outra coisa é como não ter dito. A comparação com `hoje` fica fora do
  # `rescue`: `hoje` nulo é erro de programação e tem de subir, não virar "data faltando" em laço.
  def data_digitada(texto, hoje)
    data = data_iso(texto.to_s.strip)
    data if data && data <= hoje
  end

  # Só a forma completa AAAA-MM-DD. O `Date.iso8601` aceitaria as formas reduzidas do ISO 8601 ('--03-15' com o ano do
  # relógio do servidor, '2004-336', '20041201'): o nascimento cairia no ano corrente, a idade sairia 0 e o `under_24`
  # e o preço errados, sem erro nenhum. A volta ao texto (`iso8601 == texto`) recusa '2004-1-5' e '+2004-12-01', que o
  # `strptime` aceita. `ArgumentError` cobre o `Date::Error` (que herda dele).
  def data_iso(texto)
    data = Date.strptime(texto, FORMATO_DA_DATA)
    data.iso8601 == texto ? data : nil
  rescue ArgumentError
    nil
  end

  def sexo_digitado(texto)
    sexo = texto.to_s.strip.upcase
    SEXOS.include?(sexo) ? sexo : nil
  end

  def insured(cpf, pessoa, cep)
    corpo = { 'cpf_cnpj' => cpf, 'legal_name' => pessoa['nome'], 'social_name' => '', 'gender' => pessoa['sexo'],
              'birth_date' => pessoa['data_nascimento'].iso8601 }
    cep.nil? ? corpo : corpo.merge('cep' => cep.to_s.delete('^0-9'))
  end

  def falta(faltando, papel)
    nomes = faltando.map { |campo| NOMES_DOS_CAMPOS.fetch(campo) }.join(', ')
    parametros = faltando.map { |campo| "#{papel[:prefixo]}#{campo}" }
    com_formato = faltando.map { |campo| "`#{papel[:prefixo]}#{campo}`#{FORMATOS.fetch(campo)}" }.join(', ')
    texto = "A Justos não achou pelo CPF #{papel[:de_quem]}: #{nomes}. Peça ao cliente só isso, do jeito que ele quiser " \
            "dizer e sem dizer o que foi achado, e chame de novo com #{com_formato}."
    SeguroAuto::Falta.new(codigo: 'dados_do_segurado', texto: texto, faltando: parametros)
  end

  def falta_do_cpf(papel)
    parametro = "#{papel[:prefixo]}cpf"
    texto = "O CPF #{papel[:de_quem]} falta ou não confere (os #{CPF_DIGITOS} dígitos não batem). Peça ao cliente para " \
            "conferir o CPF no documento e chame de novo com `#{parametro}`."
    SeguroAuto::Falta.new(codigo: 'dados_da_cotacao_auto', texto: texto, faltando: [parametro])
  end
end
