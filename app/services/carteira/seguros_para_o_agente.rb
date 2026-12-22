# Os seguros de um CPF já confirmado (Carteira::ClienteDoNumero), na forma que o agente lê para responder ao cliente (#4030).
# Só o que a corretora tem guardado. Sai o que o cliente pode ouvir sobre o próprio seguro; não saem o CPF, o nascimento,
# a placa, o CEP, a renovação por dentro (card, etapa, quem cuida) nem o nome da ficha, que pode ser outra pessoa.
#
# O que vale hoje vem primeiro. Na renovação antecipada as duas apólices aparecem: a de agora, que vale até o fim dela, e a
# nova, que ainda não começou. A de antes só sai quando a nova já vale. O cancelado e o vencido aparecem com a situação
# deles, só do último ano: o cliente pergunta por eles, e o agente não pode dizer que não existem.
class Carteira::SegurosParaOAgente
  MAXIMO = 10
  ANTIGO = 1.year
  VALE = 0
  VAI_VALER = 1
  VENCEU = 2
  CANCELADO = 3

  def initialize(account, documento)
    @account = account
    @documento = documento
    @hoje = Carteira::Selo.hoje(account)
  end

  # -> { seguros: [{ tipo:, seguradora:, ... }] }, com `ha_mais: true` quando passa de MAXIMO.
  def call
    apolices = Carteira::Apolice.where(account_id: @account.id, dono_documento: @documento, fim_vigencia: (@hoje - ANTIGO)..).to_a
    trocadas = apolices.select { |apolice| fase(apolice) == VALE }.filter_map(&:apolice_anterior_id)
    atuais = apolices.reject { |apolice| trocadas.include?(apolice.id) }.sort_by { |apolice| ordem(apolice) }
    { seguros: atuais.first(MAXIMO).map { |apolice| linha(apolice) }, ha_mais: (true if atuais.size > MAXIMO) }.compact
  end

  private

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
      preco_total_em_reais: Carteira::Campos.em_reais(apolice.valor_centavos), feito_em_outra_corretora: apolice.de_fora || nil }.compact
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
