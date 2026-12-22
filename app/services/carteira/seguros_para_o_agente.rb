# Os seguros de um CPF já confirmado (Carteira::ClienteDoNumero), na forma que o agente lê para responder ao cliente (#4030).
# Só o que a corretora tem guardado. Sai o que o cliente pode ouvir sobre o próprio seguro; não saem o CPF, o nascimento,
# a placa, o CEP, a renovação por dentro (card, etapa, quem cuida) nem o nome da ficha, que pode ser outra pessoa.
#
# O que vale hoje vem primeiro. Na renovação antecipada as duas apólices aparecem: a de agora, que vale até o fim dela, e a
# nova, que ainda não começou. A de antes só sai depois de terminar. O cancelado e o vencido aparecem com a situação
# deles, só do último ano: o cliente pergunta por eles, e o agente não pode dizer que não existem.
#
# As coberturas (Carteira::Coberturas) são longas: vão as do seguro pedido (`apolice`, o número) ou, sem pedido, as do único
# que vale hoje. Nos outros, `coberturas` diz como pedir. A que ainda não foi lida entra na fila agora.
class Carteira::SegurosParaOAgente
  MAXIMO = 10
  COBERTURAS_MAXIMO = 6_000
  PARA_VER = 'para ver, consulte de novo com o número desta apólice em `apolice`'.freeze
  SEM_COBERTURAS = 'não lidas: passe a pergunta para a equipe'.freeze
  HA_MAIS_COBERTURAS = 'há outras coberturas nesta apólice: se a que ele quer não está aqui, passe para a equipe'.freeze
  ANTIGO = 1.year
  VALE = 0
  VAI_VALER = 1
  VENCEU = 2
  CANCELADO = 3

  def initialize(account, documento, apolice: nil)
    @account = account
    @documento = documento
    @pedida = Carteira::Chave.numero(apolice).presence
    @hoje = Carteira::Selo.hoje(account)
  end

  # -> { seguros: [{ tipo:, seguradora:, ... }] }, com `ha_mais: true` quando passa de MAXIMO.
  def call
    atuais = sem_as_trocadas.sort_by { |apolice| ordem(apolice) }
    @valendo = atuais.select { |apolice| fase(apolice) == VALE }
    { seguros: atuais.first(MAXIMO).map { |apolice| linha(apolice) }, ha_mais: (true if atuais.size > MAXIMO) }.compact
  end

  private

  def sem_as_trocadas
    apolices = Carteira::Apolice.where(account_id: @account.id, dono_documento: @documento, fim_vigencia: (@hoje - ANTIGO)..).to_a
    trocadas = apolices.filter_map(&:apolice_anterior_id)
    apolices.reject { |apolice| fase(apolice) == VENCEU && trocadas.include?(apolice.id) }
  end

  def fase(apolice)
    return CANCELADO if apolice.cancelado_em
    return VENCEU if apolice.fim_vigencia < @hoje

    apolice.inicio_vigencia && apolice.inicio_vigencia > @hoje ? VAI_VALER : VALE
  end

  # O que vale, quem termina antes; o que já passou, o mais recente antes.
  def ordem(apolice)
    fase = fase(apolice)
    fim = apolice.fim_vigencia.jd
    [fase, fase >= VENCEU ? -fim : fim, apolice.id]
  end

  def linha(apolice)
    { tipo: apolice.tipo, ramo: apolice.ramo_original, seguradora: apolice.seguradora, numero_da_apolice: apolice.numero,
      o_que_esta_segurado: apolice.bem, comeca: apolice.inicio_vigencia&.iso8601, termina: apolice.fim_vigencia.iso8601,
      situacao: situacao(apolice), dias_para_terminar: (Carteira::Selo.dias(apolice, hoje: @hoje) if fase(apolice) == VALE),
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil,
      coberturas: coberturas(apolice) }.compact
  end

  # Só do que vale ou vai valer.
  def coberturas(apolice)
    return if fase(apolice) >= VENCEU
    return PARA_VER unless detalhar?(apolice)

    lidas = Carteira::Coberturas.de(apolice)
    Carteira::Coberturas.pedir(apolice) if lidas.nil?
    lidas.present? ? que_cabem(lidas.map { |linha| em_texto(linha) }) : SEM_COBERTURAS
  end

  def detalhar?(apolice)
    @pedida ? apolice.numero_chave == @pedida : @valendo == [apolice]
  end

  def em_texto(linha)
    valores = linha.slice(*Carteira::Coberturas::Perguntar::VALORES).map { |nome, valor| "#{nome}: #{valor}" }
    [linha['nome'], ('NÃO contratada' unless linha['contratada']), *valores, ('valor a conferir com a equipe' if linha['conferir'])]
      .compact.join(' | ')
  end

  def que_cabem(linhas)
    tamanho = 0
    cabem = linhas.take_while { |linha| (tamanho += linha.length) <= COBERTURAS_MAXIMO }
    cabem.size < linhas.size ? cabem + [HA_MAIS_COBERTURAS] : cabem
  end

  def situacao(apolice)
    case fase(apolice)
    when CANCELADO then 'cancelado'
    when VENCEU then apolice.renovado_em ? 'terminou e já foi renovado; a apólice nova está com a equipe' : 'venceu'
    when VAI_VALER then 'ainda não começou a valer'
    else valendo(apolice)
    end
  end

  def valendo(apolice)
    return 'valendo hoje, e já renovado' if apolice.renovado_em

    Carteira::Selo.com_renovacao_aberta?(apolice) ? 'valendo hoje, com a renovação em andamento' : 'valendo hoje'
  end
end
