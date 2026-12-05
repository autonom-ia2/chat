# O período a trazer (#3326): as quedas registradas da caixa que ainda não foram trazidas, ou o que a pessoa escolheu.
#
# A queda começa na última vez em que a caixa foi vista conectada (`conectada_em`), e não na primeira em que foi vista fora: as
# mensagens desse intervalo também não chegaram. Falha curta, que o motor resolveu sozinho, não é queda.
class Waha::Trazidas::Periodo
  Intervalo = Struct.new(:inicio, :fim)
  DIAS = { '7' => 7, '30' => 30 }.freeze

  def initialize(inbox, agora: Time.current)
    @inbox = inbox
    @agora = agora
  end

  # Da queda mais antiga ainda não trazida até a última volta, até 90 dias atrás. nil sem queda a trazer.
  def queda
    return @queda if defined?(@queda)

    quedas = por_trazer
    @queda = quedas.any? ? Intervalo.new([quedas.map(&:conectada_em).min, limite].max, quedas.map(&:voltou_em).max) : nil
  end

  # O que a pessoa escolheu na tela; nil quando não dá.
  def escolhido(periodo, dia: nil)
    return queda if periodo == 'queda'
    return anterior if periodo == 'anterior'

    inicio = inicio_de(periodo, dia)
    Intervalo.new(inicio, ate_agora) if inicio && inicio < ate_agora
  end

  # Quando dá para começar: o motor precisa de um tempo depois da volta.
  def comecar_em
    [@agora, ultima_volta && (ultima_volta + Waha::Trazidas::ASSENTAR)].compact.max
  end

  def ultima_volta
    return @ultima_volta if defined?(@ultima_volta)

    @ultima_volta = conexoes.maximum(:voltou_em)
  end

  private

  def inicio_de(periodo, dia)
    return comeco_do_dia(dia) if periodo == 'dia'

    DIAS[periodo].days.before(@agora) if DIAS.key?(periodo)
  end

  def limite
    Waha::Trazidas::LIMITE.before(@agora)
  end

  # Os minutos mais recentes ficam de fora: são do caminho ao vivo.
  def ate_agora
    [Waha::Trazidas::ASSENTAR.before(@agora), ultima_volta].compact.max
  end

  def conexoes
    Waha::Conexao.where(inbox_id: @inbox.id)
  end

  def por_trazer
    prontas = Waha::Trazida.pronta.where(inbox_id: @inbox.id).pluck(:periodo_inicio, :periodo_fim, :created_at)
    fechadas = conexoes.where(voltou_em: limite..).where.not(conectada_em: nil).where.not(caiu_em: nil)
    fechadas.select { |conexao| queda?(conexao) && prontas.none? { |pronta| cobre?(pronta, conexao) } }
  end

  def queda?(conexao)
    conexao.confirmada_em.present? || conexao.voltou_em - conexao.caiu_em >= Waha::Conexao::DUAS_CONFERENCIAS
  end

  # A queda que começou antes dos 90 dias conta como trazida a partir deles: mais que isso não dava para pedir.
  def cobre?(pronta, conexao)
    inicio, fim, pedida_em = pronta
    fim >= conexao.voltou_em && inicio <= [conexao.caiu_em, Waha::Trazidas::LIMITE.before(pedida_em)].max
  end

  def anterior
    ultima = Waha::Trazida.ultima_da(@inbox)
    Intervalo.new([ultima.periodo_inicio, limite].max, ultima.periodo_fim) if ultima && ultima.periodo_fim > limite
  end

  # O dia no fuso da conta, de 90 dias atrás até hoje.
  def comeco_do_dia(dia)
    fuso = Crm::Timezone::Resolver.new(account: @inbox.account).zone_or_default
    hoje = @agora.in_time_zone(fuso).to_date
    data = Date.iso8601(dia.to_s)
    data.in_time_zone(fuso) if data.between?(limite.in_time_zone(fuso).to_date, hoje)
  rescue Date::Error
    nil
  end
end
