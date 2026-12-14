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
# DADO PESSOAL (C8): só em `dados_pessoais` (coluna cifrada; o que entra lá é da `FichaDaCotacaoAuto`, inclusive a placa
# e o chassi que a consulta do carro devolveu, `@identificadores`, T13 correção 1); as colunas jsonb levam o carro sem
# placa, as condições, as opções e os planos.
#
# O erro da Justos (`Justos::Cliente::Erro`) sobe para a ferramenta tratar (`FalhasDoAuto`). Só o 4xx do
# `POST /brokers/quote` sobe como `PedidoRecusado`: é o único pedido inválido cuja mensagem da Justos volta ao modelo
# (R-P26); o de qualquer outra chamada é indisponível (T12 correção 1).
#
# VALIDADE (T12 correções 1 e 2): `expiration_date` com hora (ISO 8601) ou só a data (fim do dia no fuso da conta).
# Ausente, ilegível ou já vencida: log só com ids e indisponível ANTES dos preços e do `create!`; cotação sem validade
# futura nunca é gravada.
#
# PERSONALIZADO (T12 correção 1): o preço dos prontos é obrigatório; o personalizado que a Justos recusa (4xx no preço:
# essa combinação de coberturas não existe para este carro) fica fora dos planos, os prontos seguem e a cotação guarda
# `condicoes['personalizado_recusado']` para o resumo avisar o modelo.
class Autonomia::Agents::Tools::Native::SeguroAuto::Cotacao
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Planos = Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto
  Ficha = Autonomia::Agents::Tools::Native::SeguroAuto::FichaDaCotacaoAuto
  IDADE_DO_CONDUTOR_JOVEM = 24
  NOME_DO_PERSONALIZADO = 'Personalizado'.freeze
  TEXTO_DA_SEGURADORA = 'Para a renovação falta a seguradora atual do cliente. Pergunte qual é, sem ler a lista inteira, e ' \
                        'chame de novo com o `codigo` dela (de `seguradoras`) em `seguradora_anterior_codigo`. Se a dele não ' \
                        'está na lista, chame sem `classe_de_bonus` e sem `seguradora_anterior_codigo`: cota como seguro ' \
                        'novo.'.freeze

  # A chave do plano que a cotação grava primeiro (e regrava na repetição, R-P23): o personalizado, quando existe; senão
  # o pronto que o cliente mandou manter; senão o pronto que ele pediu pelo nome (`plano`, quando a cotação o tem); senão
  # o Completo (ou, sem ele, o último pronto: nunca uma simulação `ajuste_N`, que a `simular_seguro_auto` acrescenta no
  # fim dos planos, T13 correção 1). Sai só da cotação e do pedido, então é a mesma na primeira chamada e na repetição.
  def self.chave_inicial(cotacao, manter_plano, plano_pedido = nil)
    return Planos::PERSONALIZADO if cotacao.plano(Planos::PERSONALIZADO)

    pedida = pedida_na_cotacao(cotacao, manter_plano, plano_pedido)
    return pedida if pedida
    return Planos::COMPLETO if cotacao.plano(Planos::COMPLETO)

    cotacao.planos.reject { |plano| Planos.ajuste?(plano['chave']) }.last&.dig('chave')
  end

  # O plano que o cliente escolheu e a cotação tem: o mantido antes do pedido pelo nome; nil sem nenhum dos dois.
  def self.pedida_na_cotacao(cotacao, manter_plano, plano_pedido)
    return manter_plano if manter_plano && cotacao.plano(manter_plano)

    plano_pedido if pronto_da_cotacao?(cotacao, plano_pedido)
  end

  # O plano pedido pelo nome é uma chave de pronto da Justos e esta cotação o tem (a Justos pode não montar um deles
  # para algum carro).
  def self.pronto_da_cotacao?(cotacao, plano_pedido)
    SeguroAuto::PlanoMantido.pronto?(plano_pedido) && cotacao.plano(plano_pedido).present?
  end

  # O 4xx da cotação (`Justos::Cliente::Erro` com `PEDIDO_INVALIDO`), separado dos 4xx das outras chamadas.
  class PedidoRecusado < StandardError
    attr_reader :erro

    def initialize(erro)
      super(erro.codigo)
      @erro = erro
    end
  end

  # `contexto`: { conversa:, agent:, chave_do_pedido:, hoje:, fuso: }.
  def initialize(cliente:, pedido:, contexto:)
    @cliente = cliente
    @pedido = pedido
    @contexto = contexto
  end

  # -> [CotacaoDeAuto, nil] ou [nil, Falta]. `mantido`: o plano do `PlanoMantido.buscar`, ou nil.
  def abrir(mantido)
    renovacao, falta = renovacao_conferida
    veiculo, falta, @identificadores = SeguroAuto::VeiculoDoAuto.resolver(**dados_do_veiculo) unless falta
    pessoas, falta = pessoas_montadas unless falta
    return [nil, falta] if falta

    corpo = SeguroAuto::CorpoDaCotacaoAuto.montar(pedido: @pedido, veiculo: veiculo, insured: pessoas[:insured],
                                                  condutor: pessoas[:condutor], renovacao: renovacao,
                                                  under_24: pessoas[:under_24], comissao: acesso.comissao_efetiva)
    [guardar(cotar_na_justos(corpo), veiculo: veiculo, pessoas: pessoas, renovacao: renovacao, mantido: mantido), nil]
  end

  private

  def cotar_na_justos(corpo)
    @cliente.cotar(corpo)
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    raise unless e.codigo == Autonomia::Seguradoras::Justos::Codigos::PEDIDO_INVALIDO

    raise PedidoRecusado, e
  end

  # -> [{ 'renovacao', 'insurer_code', 'classe_de_bonus' }, nil] ou [nil, Falta('seguradora_anterior')].
  def renovacao_conferida
    return [{ 'renovacao' => false }, nil] unless @pedido.renovacao?

    lista = @cliente.seguradoras
    codigo = @pedido.codigo_da_seguradora
    return [nil, falta_da_seguradora(lista)] unless lista.any? { |seguradora| seguradora['codigo'].to_s == codigo.to_s }

    [{ 'renovacao' => true, 'insurer_code' => codigo, 'classe_de_bonus' => @pedido.classe_de_bonus }, nil]
  end

  # A lista também fica guardada para os próximos turnos (#3289, `SeguradorasDaRenovacao`).
  def falta_da_seguradora(lista)
    SeguroAuto::SeguradorasDaRenovacao.guardar(conversa: @contexto[:conversa], agent: @contexto[:agent], seguradoras: lista)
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
    expira_em = validade!(resposta)
    pedidos = planos_de(resposta, mantido)
    planos = SeguroAuto::PrecosEmParalelo.dos(cliente: @cliente, quote_id: resposta['quote_id'], planos: pedidos)
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: conversa.account, conversation: conversa, agent: @contexto[:agent], quote_id: resposta['quote_id'],
      chave_do_pedido: @contexto[:chave_do_pedido], dados_pessoais: Ficha.dados_pessoais(@pedido, pessoas, veiculo, @identificadores),
      veiculo: veiculo, condicoes: Ficha.condicoes(@pedido, renovacao, pessoas[:under_24], recusado?(pedidos, planos)),
      opcoes: resposta['opcoes'], planos: planos, expira_em: expira_em
    )
  end

  # O personalizado foi montado e não voltou com preço (4xx da Justos no preço dele).
  def recusado?(pedidos, planos)
    com = ->(lista) { lista.any? { |plano| plano['chave'] == Planos::PERSONALIZADO } }
    com.call(pedidos) && !com.call(planos)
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

  # -> [seleção de partida, ajustes do plano mantido, chave do pronto ou nil]. Sem plano mantido, a partida é o pronto
  # pedido pelo nome (`plano`), se a cotação o tem; senão o Completo.
  def partida(prontos, opcoes, mantido)
    return SeguroAuto::PlanoMantido.aplicar(mantido, opcoes: opcoes, prontos: prontos) if mantido

    pedido = prontos.find { |plano| plano['chave'] == @pedido.plano } if SeguroAuto::PlanoMantido.pronto?(@pedido.plano)
    base = pedido || prontos.find { |plano| plano['chave'] == Planos::COMPLETO } || prontos.last
    [base['selecao'], [], base['chave']]
  end

  # -> o fim da validade; ausente, ilegível ou já vencida, log só com ids e `INDISPONIVEL` (nada foi gravado).
  def validade!(resposta)
    expira_em = expira_em(resposta['expiration_date'])
    return expira_em if expira_em && expira_em > Time.current

    Rails.logger.warn("[autonomia][seguro_auto] expiracao_ilegivel conv=#{conversa.id} agente=#{@contexto[:agent].id} " \
                      "quote=#{resposta['quote_id']} vencida=#{!expira_em.nil?}")
    Autonomia::Seguradoras::Justos::Recortes.indisponivel!
  end

  def expira_em(texto)
    Time.iso8601(texto.to_s)
  rescue ArgumentError
    fim_do_dia(texto)
  end

  # Só a data: vale até o fim desse dia no fuso da conta.
  def fim_do_dia(texto)
    dia = Date.iso8601(texto.to_s)
    @contexto[:fuso].local(dia.year, dia.month, dia.day).end_of_day
  rescue ArgumentError
    nil
  end

  def conversa = @contexto[:conversa]
  def hoje = @contexto[:hoje]
  def acesso = @contexto[:agent].acesso_da_seguradora
end
