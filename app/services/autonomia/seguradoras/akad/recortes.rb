# O que sai de cada resposta da Akad (#3967): só os campos que o agente usa, nunca a resposta inteira. A cotação traz a
# comissão da corretora, e a lista de empresas traz e-mail, telefone e as empresas de outras pessoas: nada disso passa
# daqui. Resposta sem a forma esperada é `INDISPONIVEL`.
module Autonomia::Seguradoras::Akad::Recortes
  PENDENCIAS = %w[requiredModerations moderationReasons validationErrors].freeze

  module_function

  def token!(corpo)
    token = hash!(corpo)['access_token']
    token.is_a?(String) && token.present? ? token : indisponivel!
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
      'situacao' => corpo['status'], 'pendente' => PENDENCIAS.any? { |campo| corpo[campo].present? } }.merge(partes(corpo))
  end

  def partes(corpo)
    empresa = corpo['takerData'].is_a?(Hash) ? corpo['takerData'] : {}
    { 'quem_pede' => corpo['name'], 'cnpj_de_quem_pede' => corpo['identity'],
      'empresa' => empresa['name'], 'cnpj_da_empresa' => empresa['cnpj'] }
  end

  def endereco_da_minuta(corpo)
    corpo = hash!(corpo)
    corpo['success'] == true && corpo['url'].present? ? corpo['url'] : indisponivel!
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
