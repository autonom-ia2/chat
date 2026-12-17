# O que sai de cada resposta da Akad (#3967): só os campos que o agente usa, nunca a resposta inteira. A cotação traz a
# comissão da corretora, e a lista de empresas traz e-mail, telefone e as empresas de outras pessoas: nada disso passa
# daqui. Resposta sem a forma esperada é `INDISPONIVEL`.
module Autonomia::Seguradoras::Akad::Recortes
  # A cotação que virou apólice, na lista do portal.
  EMITIDA = 5
  PENDENCIAS = %w[requiredModerations moderationReasons validationErrors].freeze

  module_function

  def token!(corpo)
    token = hash!(corpo)['access_token']
    token.is_a?(String) && token.present? ? token : indisponivel!
  end

  def corretora(corpo)
    corpo = hash!(corpo)
    indisponivel! if corpo.values_at('id', 'name', 'susepNumber').any?(&:blank?)

    { 'id' => corpo['id'], 'nome' => corpo['name'], 'susep' => corpo['susepNumber'] }
  end

  # -> a empresa do CNPJ, ou nil. O limite é só para a corretora: quem fala com o cliente nunca o recebe.
  def empresa(lista, cnpj)
    indisponivel! unless lista.is_a?(Array)

    achada = lista.grep(Hash).find { |item| item['identity'].to_s == cnpj }
    return nil if achada.nil?

    grupo = achada['businessGroupFirm'].is_a?(Hash) ? achada['businessGroupFirm'] : {}
    { 'nome' => achada['name'], 'situacao' => achada['status'], 'vale_ate' => achada['expirationDate'],
      'contragarantia_assinada' => achada['isCcgSigned'] == true, 'grupo_id' => achada['businessGroupFirmId'],
      'limite' => grupo['creditLimit'], 'limite_usado' => grupo['limitUtilized'], 'limite_livre' => grupo['balance'],
      'recursos' => recursos(grupo['resourceTypes']) }
  end

  # O resultado da análise: os motivos saem só como o nome do campo que a Akad julgou.
  def analise(corpo)
    corpo = hash!(corpo)
    motivos = corpo['deniedReasons'].is_a?(Array) ? corpo['deniedReasons'].grep(Hash) : []
    { 'nome' => corpo['name'], 'situacao' => corpo['status'], 'motivos' => motivos.filter_map { |motivo| motivo['field'].presence } }
  end

  # `pendente`: a Akad pôs alguma análise ou erro na cotação, e o preço não é firme.
  def cotacao(corpo)
    corpo = hash!(corpo)
    indisponivel! unless corpo['id'].is_a?(Integer) && corpo['identifier'].present? && corpo['totalAmount'].is_a?(Numeric)

    { 'id' => corpo['id'], 'identificador' => corpo['identifier'], 'numero' => corpo['proposalNumber'],
      'operacao' => corpo['operationCode'], 'preco' => corpo['totalAmount'], 'valor_garantido' => corpo['is'],
      'parcelas' => parcelas(corpo['installments']), 'vale_ate' => corpo['validThrough'],
      'situacao' => corpo['status'], 'pendente' => pendente?(corpo) }.merge(partes(corpo))
  end

  def pendente?(corpo)
    PENDENCIAS.any? { |campo| corpo[campo].present? }
  end

  # A proposta devolve a cotação inteira de novo.
  def proposta(corpo)
    corpo = hash!(corpo)
    indisponivel! unless corpo['totalAmount'].is_a?(Numeric)

    { 'preco' => corpo['totalAmount'], 'parcelas' => parcelas(corpo['installments']), 'situacao' => corpo['status'], 'pendente' => pendente?(corpo) }
  end

  # O que a proposta e a emissão devolvem à Akad do jeito que veio (dados de quem pede e do corretor). Tem dado pessoal: só
  # para coluna cifrada, nunca para o modelo nem para o cliente. O que faltar é barrado em `Akad::PedidoDeEmissao`.
  def para_emitir(corpo)
    { 'identificador' => corpo['identifier'], 'operacao_id' => corpo['operationId'], 'operacao' => corpo['operationCode'],
      'segurado' => corpo['personalData'], 'corretor' => corpo['brokerInfo'] }
  end

  # Quem pede a garantia pode ser uma pessoa: o nome e o documento dela ficam só no `para_emitir`, que é cifrado.
  def partes(corpo)
    empresa = corpo['takerData'].is_a?(Hash) ? corpo['takerData'] : {}
    { 'empresa' => empresa['name'], 'cnpj_da_empresa' => empresa['cnpj'] }
  end

  def endereco_da_minuta(corpo)
    corpo = hash!(corpo)
    corpo['success'] == true && corpo['url'].present? ? corpo['url'] : indisponivel!
  end

  # -> o número do certificado, que identifica a garantia emitida. O 2xx sem ele pode ter emitido: a equipe confere, e
  # ninguém emite de novo.
  def certificado!(corpo)
    numero = corpo.is_a?(Hash) ? corpo['certificateNumber'] : nil
    return numero if numero.is_a?(String) && numero.present?

    raise Autonomia::Seguradoras::Akad::Erro.new(Autonomia::Seguradoras::Akad::Codigos::INDISPONIVEL, pode_ter_feito: true)
  end

  # A lista de cotações vem solta ou dentro de `data`.
  def lista(corpo)
    itens = corpo.is_a?(Hash) ? corpo['data'] : corpo
    itens.is_a?(Array) ? itens.grep(Hash) : indisponivel!
  end

  def certificado_emitido(cotacao)
    cotacao['certificateNumber'].presence&.to_s if cotacao['status'].to_i == EMITIDA
  end

  # -> a apólice do certificado, ou nil. O número e o arquivo chegam depois da emissão: até lá vêm nulos.
  def apolice(lista, certificado)
    indisponivel! unless lista.is_a?(Array)

    achada = lista.grep(Hash).find { |item| item['certificateNumber'] == certificado }
    achada && { 'numero' => achada['policyNumber'].presence, 'situacao' => achada['status'], 'arquivo' => achada['url'].presence }
  end

  # -> um item por parcela, na ordem. O `vencimento` vem no campo `inssuenceDate` da Akad, só a data. O `arquivo` é nulo
  # enquanto a Akad gera o boleto. A linha que traz outro certificado é de outro cliente; em homologação o campo vem nulo, e aí a
  # parcela repetida, ou o total de parcelas que muda ("1/2" e "2/3"), mostra que a lista misturou garantias: nada sai.
  def boletos(lista, certificado)
    indisponivel! unless lista.is_a?(Array)

    desta = lista.grep(Hash).select { |item| [nil, certificado].include?(item['certificateNumber']) }
    boletos = desta.sort_by { |item| item['installmentNumber'].to_i }.map { |item| boleto(item) }
    indisponivel! if boletos.pluck('de').uniq.many? || boletos.pluck('parcela').uniq.size < boletos.size

    boletos
  end

  # `de`: o total de parcelas, que a Akad escreve em "1/2".
  def boleto(item)
    { 'parcela' => item['installmentNumber'], 'de' => item['number'].to_s.split('/').last.to_i, 'valor' => item['value'],
      'vencimento' => item['inssuenceDate'].to_s.first(10).presence, 'situacao' => item['status'], 'arquivo' => item['urlBillet'].presence }
  end

  def parcelas(lista)
    itens = lista.is_a?(Array) ? lista.grep(Hash) : []
    itens.map { |item| { 'vezes' => item['installmentNumber'], 'valor' => item['totalInstallment'], 'total' => item['totalValue'] } }
  end

  def recursos(lista)
    itens = lista.is_a?(Array) ? lista.grep(Hash) : []
    itens.map { |item| { 'id' => item['id'], 'nome' => item['name'], 'deposito' => item['is'] } }
  end

  def hash!(valor)
    valor.is_a?(Hash) ? valor : indisponivel!
  end

  def indisponivel!
    raise Autonomia::Seguradoras::Akad::Erro, Autonomia::Seguradoras::Akad::Codigos::INDISPONIVEL
  end
end
