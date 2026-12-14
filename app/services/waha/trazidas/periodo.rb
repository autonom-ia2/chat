# O período a trazer (#3326): as quedas registradas da caixa que ainda não foram trazidas, ou o que a pessoa escolheu.
#
# A queda começa na última vez em que a caixa foi vista conectada (`conectada_em`), e não na primeira em que foi vista fora: as
# mensagens desse intervalo também não chegaram. Falha curta, que o motor resolveu sozinho, não é queda.
#
# A caixa que já estava fora na primeira conferência nunca foi vista conectada: a linha não tem `conectada_em`, e o `caiu_em` é só
# a primeira vez em que alguém olhou (o registro começou com o #3344). A última prova de que ela funcionava é a última mensagem
# que um cliente mandou e chegou ao vivo. Começar antes do que devia só traz mensagens que já estão aqui ("já existia"); começar
# depois perderia as que faltam. Sem nenhuma, a caixa nunca funcionou, e o primeiro QR Code não é volta de queda.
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
    @queda = quedas.any? ? Intervalo.new([quedas.map { |conexao| inicio_da(conexao) }.min, limite].max, quedas.map(&:voltou_em).max) : nil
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
    fechadas = conexoes.where(voltou_em: limite..).where.not(caiu_em: nil)
    fechadas.select { |conexao| queda?(conexao) && prontas.none? { |pronta| cobre?(pronta, conexao) } && inicio_da(conexao) }
  end

  # Sem nenhuma mensagem de cliente antes, a caixa nunca funcionou (a nova, que só foi lida no primeiro QR Code): nil, e não é queda.
  def inicio_da(conexao)
    @inicios ||= {}
    @inicios.fetch(conexao.id) { @inicios[conexao.id] = conexao.conectada_em || ultima_do_cliente_antes(conexao.caiu_em) }
  end

  # Só a que chegou ao vivo: a trazida tem a data dela, e não prova que a caixa funcionava. A conversa "Integração WhatsApp" também
  # não conta: o conector deixa nela os avisos de QR e de vínculo, que chegam justamente quando a caixa não funciona.
  def ultima_do_cliente_antes(momento)
    conversas = Conversation.where(inbox_id: @inbox.id).fora_da_integracao_whatsapp
    Message.where(inbox_id: @inbox.id, conversation_id: conversas.select(:id), created_at: ...momento).incoming
           .where('additional_attributes ->> ? IS NULL', Waha::Trazida::CHAVE).reorder(nil).maximum(:created_at)
  end

  def queda?(conexao)
    conexao.confirmada_em.present? || conexao.voltou_em - conexao.caiu_em >= Waha::Conexao::DUAS_CONFERENCIAS
  end

  # A trazida cobre a queda do começo dela (`inicio_da`) até a volta. A que começou antes dos 90 dias conta como trazida a partir
  # deles: mais que isso não dava para pedir. As contas sem consulta vêm antes, para a tela não ler as mensagens à toa.
  def cobre?(pronta, conexao)
    inicio, fim, pedida_em = pronta
    return false if fim < conexao.voltou_em
    return true if inicio <= Waha::Trazidas::LIMITE.before(pedida_em)

    comeco = inicio_da(conexao)
    comeco.present? && inicio <= comeco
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
