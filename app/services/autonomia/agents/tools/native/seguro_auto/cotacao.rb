# A COTAÇÃO NOVA do Seguro Auto Justos (#3273, T12): a parte de `cotar_seguro_auto` que fala com a Justos e grava a
# `CotacaoDeAuto`, fora da ferramenta para ela ficar abaixo do teto. Recebe o pedido já conferido (`PedidoDoAuto`, sem
# falta) e devolve a cotação gravada, ou a `Falta` do que a Justos não deixou cotar. Não grava o plano na Justos (o PUT
# anual e o PDF são da `Gravacao`, chamada pela ferramenta depois) e não registra recusa (a ferramenta despacha a
# `Falta` pelo código, com a chamada literal).
#
# Ordem (plano T12, passos 5 a 10): a renovação (a seguradora na lista da Justos), o veículo (`VeiculoDoAuto`), o
# segurado e o condutor principal (`Segurado`), o `under_24`, a cotação (`Justos::Cliente#cotar`), os planos (os
# prontos e, com `coberturas` ou `manter_plano`, o `personalizado`), os preços em paralelo e só então a linha.
#
# DADO PESSOAL (C8): CPF, placa, chassi, CEPs, nome, nascimento e sexo achados pelo CPF, o condutor, e-mail e telefone
# vão só em `dados_pessoais` (coluna cifrada); as colunas jsonb levam o carro sem placa, as condições, as opções e os
# planos. O erro da Justos (`Justos::Cliente::Erro`) sobe para a ferramenta tratar (`FalhasDoAuto`).
class Autonomia::Agents::Tools::Native::SeguroAuto::Cotacao
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Planos = Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto
  IDADE_DO_CONDUTOR_JOVEM = 24
  NOME_DO_PERSONALIZADO = 'Personalizado'.freeze
  TEXTO_DA_SEGURADORA = 'Para a renovação falta a seguradora atual do cliente. Pergunte qual é, sem ler a lista inteira, e ' \
                        'chame de novo com o `codigo` dela (de `seguradoras`) em `seguradora_anterior_codigo`. Se a dele não ' \
                        'está na lista, chame sem `classe_de_bonus` e sem `seguradora_anterior_codigo`: cota como seguro ' \
                        'novo.'.freeze

  # A chave do plano que a cotação grava primeiro (e regrava na repetição, R-P23): o personalizado, quando existe; senão
  # o pronto que o cliente mandou manter; senão o Completo (ou, sem ele, o último pronto). Sai só da cotação e do
  # pedido, então é a mesma na primeira chamada e na repetição.
  def self.chave_inicial(cotacao, manter_plano)
    return Planos::PERSONALIZADO if cotacao.plano(Planos::PERSONALIZADO)
    return manter_plano if manter_plano && cotacao.plano(manter_plano)

    cotacao.plano(Planos::COMPLETO) ? Planos::COMPLETO : cotacao.planos.last&.dig('chave')
  end

  # `contexto`: { conversa:, agent:, chave_do_pedido:, hoje: }.
  def initialize(cliente:, pedido:, contexto:)
    @cliente = cliente
    @pedido = pedido
    @contexto = contexto
  end

  # -> [CotacaoDeAuto, nil] ou [nil, Falta]. `mantido`: o plano do `PlanoMantido.buscar`, ou nil.
  def abrir(mantido)
    renovacao, falta = renovacao_conferida
    veiculo, falta = SeguroAuto::VeiculoDoAuto.resolver(**dados_do_veiculo) unless falta
    pessoas, falta = pessoas_montadas unless falta
    return [nil, falta] if falta

    corpo = SeguroAuto::CorpoDaCotacaoAuto.montar(pedido: @pedido, veiculo: veiculo, insured: pessoas[:insured],
                                                  condutor: pessoas[:condutor], renovacao: renovacao,
                                                  under_24: pessoas[:under_24], comissao: acesso.comissao_efetiva)
    [guardar(@cliente.cotar(corpo), veiculo: veiculo, pessoas: pessoas, renovacao: renovacao, mantido: mantido), nil]
  end

  private

  # -> [{ 'renovacao', 'insurer_code', 'classe_de_bonus' }, nil] ou [nil, Falta('seguradora_anterior')].
  def renovacao_conferida
    return [{ 'renovacao' => false }, nil] unless @pedido.renovacao?

    lista = @cliente.seguradoras
    codigo = @pedido.codigo_da_seguradora
    return [nil, falta_da_seguradora(lista)] unless lista.any? { |seguradora| seguradora['codigo'].to_s == codigo.to_s }

    [{ 'renovacao' => true, 'insurer_code' => codigo, 'classe_de_bonus' => @pedido.classe_de_bonus }, nil]
  end

  def falta_da_seguradora(lista)
    SeguroAuto::Falta.new(codigo: 'seguradora_anterior', texto: TEXTO_DA_SEGURADORA, faltando: %w[seguradora_anterior_codigo],
                          extra: { 'seguradoras' => lista })
  end

  def dados_do_veiculo
    { cliente: @cliente, placa: @pedido.placa, chassi: @pedido.chassi, versao_fipe: @pedido.versao_fipe,
      zero_km: @pedido.zero_km, hoje: hoje }
  end

  # O segurado e, quando outra pessoa dirige mais, o condutor principal, cada um com os campos digitados DELE (contrato
  # T12 do ledger). `under_24` = segurado < 24 ou condutor < 24 ou o cliente contou que alguém < 24 dirige (R-J6).
  # -> [{ insured:, condutor:, under_24: }, nil] ou [nil, Falta].
  def pessoas_montadas
    insured, idade, falta = SeguroAuto::Segurado.montar(cliente: @cliente, cpf: @pedido.cpf, digitados: @pedido.digitados,
                                                        cep: @pedido.cep_residencia, hoje: hoje)
    return [nil, falta] if falta

    condutor, idade_do_condutor, falta = condutor_montado
    return [nil, falta] if falta

    jovem = [idade, idade_do_condutor].compact.any? { |anos| anos < IDADE_DO_CONDUTOR_JOVEM } || @pedido.menor_de_24_contado?
    [{ insured: insured, condutor: condutor, under_24: jovem }, nil]
  end

  # -> [{ 'pessoa', 'parentesco' }, idade, nil], [nil, nil, nil] sem condutor, ou [nil, nil, Falta].
  def condutor_montado
    dados = @pedido.condutor
    return [nil, nil, nil] if dados.nil?

    pessoa, idade, falta = SeguroAuto::Segurado.montar(cliente: @cliente, cpf: dados['cpf'], digitados: dados['digitados'],
                                                       cep: nil, hoje: hoje, papel: :condutor_principal)
    falta ? [nil, nil, falta] : [{ 'pessoa' => pessoa, 'parentesco' => dados['parentesco'] }, idade, nil]
  end

  def guardar(resposta, veiculo:, pessoas:, renovacao:, mantido:)
    planos = SeguroAuto::PrecosEmParalelo.dos(cliente: @cliente, quote_id: resposta['quote_id'],
                                              planos: planos_de(resposta, mantido))
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: conversa.account, conversation: conversa, agent: @contexto[:agent], quote_id: resposta['quote_id'],
      chave_do_pedido: @contexto[:chave_do_pedido], dados_pessoais: dados_pessoais(pessoas), veiculo: veiculo,
      condicoes: condicoes(renovacao, pessoas[:under_24]), opcoes: resposta['opcoes'], planos: planos,
      expira_em: expira_em(resposta['expiration_date'])
    )
  end

  # Os prontos da Justos e, com `coberturas` ou com um plano mantido que não é pronto desta cotação, o personalizado:
  # a seleção de partida (o Completo, ou a do plano mantido) com as coberturas pedidas por cima.
  def planos_de(resposta, mantido)
    prontos = Planos.prontos(resposta)
    Autonomia::Seguradoras::Justos::Recortes.indisponivel! if prontos.empty?

    base, ajustes, pronto = partida(prontos, resposta['opcoes'], mantido)
    return prontos if pronto && @pedido.coberturas.empty?

    selecao, pedidos = SeguroAuto::CoberturasPedidas.aplicar(opcoes: resposta['opcoes'], base: base, pedidos: @pedido.coberturas)
    prontos + [{ 'chave' => Planos::PERSONALIZADO, 'nome' => NOME_DO_PERSONALIZADO, 'selecao' => selecao,
                 'ajustes' => ajustes + pedidos }]
  end

  # -> [seleção de partida, ajustes do plano mantido, chave do pronto ou nil].
  def partida(prontos, opcoes, mantido)
    return SeguroAuto::PlanoMantido.aplicar(mantido, opcoes: opcoes, prontos: prontos) if mantido

    completo = prontos.find { |plano| plano['chave'] == Planos::COMPLETO } || prontos.last
    [completo['selecao'], [], completo['chave']]
  end

  def dados_pessoais(pessoas)
    insured = pessoas[:insured]
    { 'cpf' => @pedido.cpf, 'placa' => @pedido.placa.presence, 'chassi' => @pedido.chassi.presence,
      'cep_residencia' => @pedido.cep_residencia, 'cep_pernoite' => @pedido.cep_pernoite, 'nome' => insured['legal_name'],
      'nascimento' => insured['birth_date'], 'sexo' => insured['gender'], 'condutor_principal' => condutor(pessoas[:condutor]),
      'email' => @pedido.contato['email'], 'telefone' => @pedido.contato['telefone'] }.compact
  end

  def condutor(dados)
    return if dados.nil?

    pessoa = dados['pessoa']
    { 'cpf' => pessoa['cpf_cnpj'], 'nome' => pessoa['legal_name'], 'nascimento' => pessoa['birth_date'],
      'sexo' => pessoa['gender'], 'parentesco' => dados['parentesco'] }
  end

  def condicoes(renovacao, under_24)
    { 'renovacao' => renovacao['renovacao'], 'insurer_code' => renovacao['insurer_code'],
      'classe_de_bonus' => renovacao['classe_de_bonus'], 'codigo_ci' => @pedido.codigo_ci, 'under_24' => under_24,
      'leilao' => @pedido.leilao?, 'inicio_vigencia' => @pedido.contato['inicio_vigencia'] }
  end

  # Sem `expiration_date` legível a cotação nasce vencida (`CotacaoDeAuto#vencida?`): preço sem validade não é garantido.
  def expira_em(texto)
    Time.iso8601(texto.to_s)
  rescue ArgumentError
    nil
  end

  def conversa = @contexto[:conversa]
  def hoje = @contexto[:hoje]
  def acesso = @contexto[:agent].acesso_da_seguradora
end
