# O VEÍCULO da cotação do Seguro Auto Justos (#3273): consulta a placa (ou o chassi) na Justos e devolve o carro que vai
# para a cotação, ou o que falta para cotar (`Falta`). O código FIPE, o preço FIPE e os anos saem SEMPRE da consulta,
# nunca do modelo de IA (R3); o modelo só manda o número da versão que o cliente escolheu na lista (`versao_fipe`) e,
# quando perguntado, se o carro é 0 km.
#
# As barreiras do perfil ficam aqui, no servidor (condições gerais anuais v4): carro com mais de 20 anos de fabricação e
# FIPE acima de R$ 250 mil são `fora_do_perfil`, com `extra['motivo']` (`idade` ou `fipe`) para a nota da equipe
# (`FalhasDoAuto.nota_fora_do_perfil`, chamada pela ferramenta, que tem a conversa). Com várias versões, a versão
# escolhida é que define o preço FIPE; se todas passam do teto, nem se pergunta a versão.
#
# Placa ou chassi que a Justos não acha volta como `Falta('veiculo_nao_encontrado')` (R-P17); com os dois na chamada, a
# placa não achada ainda tenta o chassi (o cliente não repete o que já deu). Carro achado sem nenhuma versão FIPE com
# preço, ou sem o ano do modelo, é `Falta('veiculo_sem_fipe')`, que manda passar para a equipe: outra conduta, outro
# código. Sem o ano do modelo a cotação iria sem `vehicle_model_year` e voltaria 400 genérico, e o modelo pediria para
# conferir placa, CPF e CEP, que não são o problema; e o 0 km nunca seria perguntado. As outras falhas da
# Justos sobem como `Justos::Cliente::Erro`, para a ferramenta tratar (`FalhasDoAuto`). O carro devolvido não tem placa
# nem chassi (a coluna `veiculo` da cotação não leva dado pessoal); leva só por onde foi achado (`origem`: `placa` ou
# `chassi`, T12 correção 1): a cotação manda só esse identificador. Leva também quantas versões FIPE com preço a placa
# tinha (`versoes`, T14 correção 3): com uma só, o "veículo não confere" do convert não se resolve trocando a versão. A
# placa e o chassi que a Justos devolveu na consulta vêm à parte, no terceiro item de `resolver`, só para
# `dados_pessoais` (T13 correção 1: o mesmo carro achado pela placa numa cotação e pelo chassi em outra é reconhecido
# pela `PropostaNoMesmoCarro`).
module Autonomia::Agents::Tools::Native::SeguroAuto::VeiculoDoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Codigos = Autonomia::Seguradoras::Justos::Codigos

  FIPE_MAXIMA = 250_000
  IDADE_MAXIMA = 20
  SIM = [true, 'true'].freeze
  NAO = [false, 'false'].freeze
  NAO_ACHADO = [Codigos::NAO_ENCONTRADO, Codigos::PEDIDO_INVALIDO].freeze
  ORIGEM_PLACA = 'placa'.freeze
  ORIGEM_CHASSI = 'chassi'.freeze

  TEXTOS = {
    sem_veiculo: 'Falta a placa ou o chassi do carro. Peça ao cliente e chame de novo.',
    nao_encontrado: 'A Justos não achou o carro por esse dado. Peça ao cliente para conferir a placa ou mandar o chassi, ' \
                    'que está no documento do carro, e chame de novo.',
    chassi_nao_encontrado: 'A Justos não achou o carro por esse chassi. Peça ao cliente para conferir o chassi no ' \
                           'documento ou mandar a placa, e chame de novo.',
    nao_encontrado_nos_dois: 'A Justos não achou o carro nem pela placa nem pelo chassi. Peça ao cliente para conferir os ' \
                             'dois no documento do carro e chame de novo.',
    sem_versao: 'A Justos achou o carro, mas sem versão FIPE com preço, e não dá para cotar por aqui. Passe a conversa ' \
                'para a equipe, sem mostrar o erro.',
    sem_ano: 'A Justos achou o carro, mas sem o ano do modelo, e não dá para cotar por aqui. Passe a conversa para a ' \
             'equipe, sem mostrar o erro.',
    versao_fipe: 'Esta placa tem mais de uma versão. Mostre a lista curta de `versoes` ao cliente, pergunte qual é a dele ' \
                 'e chame de novo com o número escolhido em `versao_fipe`.',
    zero_km: 'O carro é do ano atual ou do próximo. Pergunte só se ele é 0 km e chame de novo com `zero_km`.',
    fipe: "Este carro tem FIPE acima de R$ #{FIPE_MAXIMA / 1000} mil, fora do perfil da Justos. Diga ao cliente em uma " \
          'frase que a Justos não oferece este seguro para esse carro e passe a conversa para a equipe.',
    idade: "Este carro tem mais de #{IDADE_MAXIMA} anos de fabricação, fora do perfil da Justos. Diga ao cliente em uma " \
           'frase que a Justos não oferece este seguro para esse carro e passe a conversa para a equipe.'
  }.freeze

  module_function

  # -> [veiculo, nil, identificadores] ou [nil, Falta]. `veiculo`: { 'marca', 'modelo', 'ano_modelo', 'ano_fabricacao',
  # 'fipe_code', 'fipe_preco', 'zero_km', 'origem' }. `identificadores`: { 'placa', 'chassi' } da consulta (dado pessoal:
  # só para `dados_pessoais`). `versao_fipe`: o número (1, 2...) da versão na lista devolvida antes. `hoje`: a data da
  # conta (o ano decide o 0 km e a idade do carro).
  def resolver(cliente:, placa:, chassi:, versao_fipe:, zero_km:, hoje:) # rubocop:disable Metrics/ParameterLists
    dados, falta = consultar(cliente, placa, chassi)
    return [nil, falta] if falta

    versoes = com_preco(dados['fipes_info'])
    falta = barreira_da_idade(dados, hoje) || barreira_do_ano(dados) || barreira_das_versoes(versoes)
    return [nil, falta] if falta

    veiculo, falta = escolher(dados, versoes, versao_fipe, zero_km, hoje)
    falta ? [nil, falta] : [veiculo, nil, identificadores(dados)]
  end

  # A placa e o chassi que a Justos devolveu, só letras e dígitos; o que não veio, ou veio fora da forma de placa ou de
  # chassi (`IdentificadorDoVeiculo`), fica nil. Um identificador genérico da Justos (um "0", um texto qualquer) nunca
  # faz a `PropostaNoMesmoCarro` tomar outro carro pelo mesmo.
  def identificadores(dados)
    achados = dados[Autonomia::Seguradoras::Justos::Recortes::IDENTIFICADORES].to_h
    placa = so_letras_e_digitos(achados['placa'])
    chassi = so_letras_e_digitos(achados['chassi'])
    { 'placa' => (placa if SeguroAuto::IdentificadorDoVeiculo.placa?(placa)),
      'chassi' => (chassi if SeguroAuto::IdentificadorDoVeiculo.chassi?(chassi)) }
  end

  # A placa primeiro; o chassi quando não há placa ou quando a placa não foi achada. -> [dados, nil] ou [nil, Falta].
  def consultar(cliente, placa, chassi)
    placa = so_letras_e_digitos(placa)
    chassi = so_letras_e_digitos(chassi)
    return [nil, falta('dados_da_cotacao_auto', :sem_veiculo, faltando: %w[placa])] if placa.empty? && chassi.empty?
    return pelo_chassi(cliente, chassi, faltando: %w[chassi], texto: :chassi_nao_encontrado) if placa.empty?

    dados = achado { cliente.veiculo_por_placa(placa) }
    return [dados.merge('origem' => ORIGEM_PLACA), nil] if dados
    return [nil, falta('veiculo_nao_encontrado', :nao_encontrado, faltando: %w[placa])] if chassi.empty?

    pelo_chassi(cliente, chassi, faltando: %w[placa chassi], texto: :nao_encontrado_nos_dois)
  end

  def pelo_chassi(cliente, chassi, faltando:, texto:)
    dados = achado { cliente.veiculo_por_chassi(chassi) }
    dados ? [dados.merge('origem' => ORIGEM_CHASSI), nil] : [nil, falta('veiculo_nao_encontrado', texto, faltando: faltando)]
  end

  # O resultado da consulta, ou nil quando a Justos não acha (404) ou recusa o dado da consulta (outro 4xx: o carro não
  # foi achado por esse dado, T12 correção 2); as outras falhas sobem.
  def achado
    yield
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    raise unless NAO_ACHADO.include?(e.codigo)

    nil
  end

  # Antes de perguntar a versão: carro velho demais, nenhuma versão com preço, ou todas as versões acima do teto.
  def barreira_da_idade(dados, hoje)
    fabricacao = inteiro(dados['manufacturing_year']) || inteiro(dados['model_year'])
    return if fabricacao.nil? || hoje.year - fabricacao <= IDADE_MAXIMA

    fora_do_perfil('idade')
  end

  # Depois da idade (a fabricação acima de 20 anos já diz "fora do perfil", com nota): sem ano do modelo inteiro e
  # positivo não há cotação.
  def barreira_do_ano(dados)
    ano_modelo = inteiro(dados['model_year'])
    falta('veiculo_sem_fipe', :sem_ano) unless ano_modelo&.positive?
  end

  def barreira_das_versoes(versoes)
    return falta('veiculo_sem_fipe', :sem_versao) if versoes.empty?

    fora_do_perfil('fipe') if versoes.all? { |versao| acima_do_teto?(versao) }
  end

  def escolher(dados, versoes, versao_fipe, zero_km, hoje)
    versao = versoes.one? ? versoes.first : da_lista(versoes, versao_fipe)
    return [nil, lista_de_versoes(versoes)] if versao.nil?
    return [nil, fora_do_perfil('fipe')] if acima_do_teto?(versao)

    ano_modelo = inteiro(dados['model_year'])
    zero = zero_km_de(ano_modelo, zero_km, hoje)
    return [nil, falta('zero_km', :zero_km, faltando: %w[zero_km])] if zero.nil?

    [veiculo(dados, versao, ano_modelo, zero).merge('versoes' => versoes.size), nil]
  end

  def veiculo(dados, versao, ano_modelo, zero)
    { 'marca' => dados['brand'], 'modelo' => versao['description'].presence || dados['model'], 'ano_modelo' => ano_modelo,
      'ano_fabricacao' => inteiro(dados['manufacturing_year']), 'fipe_code' => versao['fipe_code'],
      'fipe_preco' => versao['fipe_price'], 'zero_km' => zero, 'origem' => dados['origem'] }
  end

  # O número da versão vem do modelo (inteiro ou texto com dígitos); fora da lista é como não ter escolhido.
  def da_lista(versoes, versao_fipe)
    indice = inteiro(versao_fipe)
    return if indice.nil? || !indice.between?(1, versoes.size)

    versoes[indice - 1]
  end

  def lista_de_versoes(versoes)
    lista = versoes.each_with_index.map { |versao, posicao| { 'indice' => posicao + 1, 'descricao' => versao['description'] } }
    falta('versao_fipe', :versao_fipe, faltando: %w[versao_fipe], extra: { 'versoes' => lista })
  end

  # Carro de ano anterior ao atual nunca é 0 km; do ano atual ou do próximo, só o cliente diz (nil = ainda não disse).
  # O ano do modelo já foi conferido (`barreira_do_ano`).
  def zero_km_de(ano_modelo, zero_km, hoje)
    return false if ano_modelo < hoje.year
    return true if SIM.include?(zero_km)

    false if NAO.include?(zero_km)
  end

  # Só a versão com preço FIPE numérico e positivo conta: sem preço, a barreira do teto passaria em silêncio (`nil.to_d`
  # é zero) e a cotação seguiria sem FIPE. A lista é a mesma em toda chamada, então o número da versão não muda.
  def com_preco(versoes)
    versoes.select { |versao| preco_fipe(versao)&.positive? }
  end

  def acima_do_teto?(versao)
    preco_fipe(versao) > FIPE_MAXIMA
  end

  def preco_fipe(versao)
    BigDecimal(versao['fipe_price'].to_s, exception: false)
  end

  def fora_do_perfil(motivo)
    falta('fora_do_perfil', motivo.to_sym, extra: { 'motivo' => motivo })
  end

  def falta(codigo, texto, faltando: [], extra: {})
    SeguroAuto::Falta.new(codigo: codigo, texto: TEXTOS.fetch(texto), faltando: faltando, extra: extra)
  end

  def so_letras_e_digitos(valor)
    valor.to_s.upcase.delete('^A-Z0-9')
  end

  def inteiro(valor)
    Integer(valor.to_s, 10, exception: false)
  end
end
