# OS RÓTULOS das coberturas do Seguro Auto Justos (#3273): o texto curto, em português, de cada peril escolhido, para
# o modelo dizer ao cliente o que o plano cobre. Sai do valor da opção (`coverage_amount`, `deductible`) e das tabelas
# de `CoberturasPedidas`, nunca da `description` da cotação: ela nasce mensal ("1x por mes") e o seguro aqui é anual.
module Autonomia::Agents::Tools::Native::SeguroAuto::RotulosDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem

  # A ordem em que o cliente lê: o que protege o carro, terceiros, depois carro reserva e assistências.
  ORDEM = %w[roubo-e-furto colisao-e-desastres-naturais incendio danos-materiais danos-corporais danos-morais
             morte-e-invalidez backup-car assistencia-vidros assistencia-24h assistencia-lataria-e-pintura
             assistencia-contra-buracos home-assistance].freeze
  VALORES = { 'danos-materiais' => 'Danos materiais', 'danos-corporais' => 'Danos corporais',
              'danos-morais' => 'Danos morais', 'morte-e-invalidez' => 'Morte e invalidez' }.freeze
  # Perils de uma opção só: o rótulo é o nome; com franquia (`deductible` > 0), o valor dela entre parênteses.
  UNICOS = { 'roubo-e-furto' => 'Roubo e furto', 'assistencia-24h' => 'Assistência 24h',
             'assistencia-vidros' => 'Assistência de vidros', 'home-assistance' => 'Assistência residencial',
             'assistencia-lataria-e-pintura' => 'Assistência de lataria e pintura',
             'assistencia-contra-buracos' => 'Assistência contra buracos' }.freeze
  # Colisão só perda total não tem franquia; as outras levam o valor dela.
  COLISAO = { 'collision-total-loss' => 'Colisão só perda total',
              'franquia-10' => 'Colisão perda total e parcial, franquia majorada',
              'franquia-7.5' => 'Colisão perda total e parcial, franquia básica',
              'franquia-5' => 'Colisão perda total e parcial, franquia reduzida' }.freeze
  INCENDIO = { 'fire-total-loss' => 'Incêndio só perda total', 'fire-partial-loss' => 'Incêndio perda total e parcial' }.freeze
  MIL = 1000

  module_function

  # -> ['Roubo e furto', 'Colisão perda total e parcial, franquia reduzida de R$ 7.596,55', 'Danos materiais R$ 100 mil',
  # ...] na `ORDEM`. Peril ou slug que não conhecemos fica de fora: nunca mostramos slug ao cliente (ver `sem_rotulo`).
  def da_selecao(selecao, opcoes)
    ORDEM.filter_map do |peril|
      slug = selecao.to_h[peril]
      rotulo(peril, slug, opcoes) unless slug.nil?
    end
  end

  # -> [{ 'peril', 'slug' }] do que está na seleção (e no preço) mas ficou fora de `da_selecao` (peril novo da Justos,
  # slug fora das tabelas ou das opções). Puro: quem chama (T12/T13) rastreia pelo método local do R-P9, só com peril e
  # slug, para a cobertura que falta na lista não sumir sem ninguém saber.
  def sem_rotulo(selecao, opcoes)
    selecao.to_h.filter_map do |peril, slug|
      { 'peril' => peril, 'slug' => slug } unless slug.nil? || rotulo(peril, slug, opcoes)
    end
  end

  def rotulo(peril, slug, opcoes)
    return nil unless ORDEM.include?(peril)

    da_opcao(peril, Array(opcoes.to_h[peril]).find { |opcao| opcao['slug'] == slug })
  end

  # O rótulo de uma opção (`{ 'slug', 'coverage_amount', 'deductible' }`) do peril; nil sem opção ou sem rótulo.
  def da_opcao(peril, opcao)
    return nil if opcao.nil?
    return valor(VALORES[peril], opcao['coverage_amount']) if VALORES.key?(peril)
    return com_franquia(UNICOS[peril], opcao['deductible']) if UNICOS.key?(peril)

    de_lista(peril, opcao)
  end

  def de_lista(peril, opcao)
    slug = opcao['slug']
    case peril
    when SeguroAuto::CoberturasPedidas::PERIL_DA_COLISAO then colisao(slug, opcao['deductible'])
    when SeguroAuto::CoberturasPedidas::PERIL_DO_INCENDIO then INCENDIO[slug]
    when SeguroAuto::CoberturasPedidas::PERIL_DO_CARRO_RESERVA
      dias = SeguroAuto::CoberturasPedidas::DIAS[slug]
      "Carro reserva de #{dias} dias" if dias
    end
  end

  # 'Danos materiais R$ 100 mil'; valor que não fecha em mil sai em reais.
  def valor(nome, quantia)
    numero = BigDecimal(quantia.to_s, exception: false)
    return nil if numero.nil? || !numero.positive?

    "#{nome} #{quantia_em_texto(numero)}"
  end

  def quantia_em_texto(numero)
    milhares = numero / MIL
    milhares.frac.zero? ? "R$ #{milhares.to_i} mil" : SeguroViagem::Dinheiro.brl(numero)
  end

  def colisao(slug, dedutivel)
    nome = COLISAO[slug]
    return nome if nome.nil? || slug == 'collision-total-loss' || !positivo?(dedutivel)

    "#{nome} de #{SeguroViagem::Dinheiro.brl(BigDecimal(dedutivel.to_s).round(2))}"
  end

  def com_franquia(nome, dedutivel)
    return nome unless positivo?(dedutivel)

    "#{nome} (franquia de #{SeguroViagem::Dinheiro.brl(BigDecimal(dedutivel.to_s).round(2))})"
  end

  def positivo?(valor)
    BigDecimal(valor.to_s, exception: false)&.positive? || false
  end
end
