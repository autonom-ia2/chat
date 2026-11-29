# O que sai de cada resposta da Justos (#3273): `slice` explícito dos campos que o agente usa, nunca a resposta "como
# veio". A cotação traz a comissão (`commission`, `price_breakdown`) e o nome do dono do CPF (`user`); o preço traz
# `commission_amount` e `premium_amount`; a consulta do veículo traz placa e chassi. Nada disso passa daqui, menos a
# placa e o chassi do carro, que saem separados em `identificadores` (T13 correção 1: só para `dados_pessoais`, a coluna
# cifrada, nunca para o carro da cotação nem para o modelo). Resposta sem a forma esperada é `INDISPONIVEL`.
module Autonomia::Seguradoras::Justos::Recortes
  SEXOS = %w[M F].freeze
  CAMPOS_DO_VEICULO = %w[manufacturing_year model_year brand model].freeze
  CAMPOS_DA_FIPE = %w[fipe_code description fipe_price].freeze
  IDENTIFICADORES = 'identificadores'.freeze
  CAMPOS_DA_OPCAO = %w[slug coverage_amount deductible].freeze
  # Só o que vira preço ao cliente: nunca `commission_amount`, `premium_amount` nem `discount`.
  CAMPOS_DA_PARCELA = %w[months amount total_amount].freeze

  module_function

  # O token do parceiro ou o Bearer do login.
  def token!(corpo)
    token = corpo.is_a?(Hash) ? corpo['token'] : nil
    return token if token.is_a?(String) && token.present?

    indisponivel!
  end

  # Os campos do carro sem chassi nem placa; os dois (a consulta devolve ambos) vão à parte, em `identificadores`, para
  # a cotação reconhecer o mesmo carro achado pela placa numa vez e pelo chassi em outra (T13 correção 1).
  def veiculo(corpo)
    corpo = hash!(corpo)
    corpo.slice(*CAMPOS_DO_VEICULO).merge('fipes_info' => hashes(corpo['fipes_info']).map { |fipe| fipe.slice(*CAMPOS_DA_FIPE) },
                                          IDENTIFICADORES => { 'placa' => corpo['plate'], 'chassi' => corpo['chassi'] })
  end

  # -> { 'nome', 'nascimento' (Date ou nil), 'sexo' ('M', 'F' ou nil) }, sem o CPF.
  def pessoa(corpo)
    corpo = hash!(corpo)
    { 'nome' => corpo['name'].to_s.strip.presence, 'nascimento' => data_de(corpo['birthday']),
      'sexo' => SEXOS.include?(corpo['sex']) ? corpo['sex'] : nil }
  end

  # A lista vazia conta como falha.
  def seguradoras(lista)
    itens = hashes(lista)
    indisponivel! if itens.empty?

    itens.map { |item| { 'codigo' => item['code'], 'nome' => item['name'] } }
  end

  # -> { 'quote_id', 'opcoes' => { peril => [{ 'slug', 'coverage_amount', 'deductible' }] }, 'plans' => [{ 'name',
  # 'coverages_selected' }], 'expiration_date' }. Sem `price`, `price_breakdown` (traz a comissão) nem `annual_price`
  # (é o mensal × 12, não o preço anual).
  def cotacao(resposta)
    resposta = hash!(resposta)
    quote_id = resposta['quote_id'].to_s.presence
    disponiveis = resposta['coverages_available']
    indisponivel! unless quote_id && disponiveis.is_a?(Hash)

    { 'quote_id' => quote_id, 'opcoes' => opcoes_de(disponiveis), 'plans' => planos_de(resposta['plans']),
      'expiration_date' => resposta['expiration_date'] }
  end

  # -> o anual fatiado `{ 'total', 'installments' => [{ 'months', 'amount', 'total_amount' }] }` (o `monthly` não sai).
  def preco_anual(resposta)
    anual = hash!(resposta)['annual']
    indisponivel! unless anual.is_a?(Hash) && anual['installments'].is_a?(Array)

    { 'total' => anual['total'], 'installments' => hashes(anual['installments']).map { |parcela| parcela.slice(*CAMPOS_DA_PARCELA) } }
  end

  def hash!(valor)
    valor.is_a?(Hash) ? valor : indisponivel!
  end

  def hashes(valor)
    valor.is_a?(Array) ? valor.select { |item| item.is_a?(Hash) } : []
  end

  def opcoes_de(disponiveis)
    disponiveis.to_h do |peril, dados|
      opcoes = dados.is_a?(Hash) ? hashes(dados['peril_options']) : []
      [peril, opcoes.map { |opcao| opcao.slice(*CAMPOS_DA_OPCAO) }]
    end
  end

  def planos_de(planos)
    hashes(planos).map do |plano|
      selecao = plano['coverages_selected']
      { 'name' => plano['name'], 'coverages_selected' => selecao.is_a?(Hash) ? selecao : {} }
    end
  end

  def data_de(texto)
    Date.strptime(texto.to_s, '%d/%m/%Y')
  rescue Date::Error
    nil
  end

  def indisponivel!
    raise Autonomia::Seguradoras::Justos::Cliente::Erro, Autonomia::Seguradoras::Justos::Codigos::INDISPONIVEL
  end
end
