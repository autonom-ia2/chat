# Vender na conversa (#4010): o que o turno sabe além do produto, para os Trechos aceitarem na fala. Um agente que já era da conta
# segue fazendo o que fazia: o horário que a agenda devolveu, o preço do catálogo e "amanhã, dia 24" saem.
#
# - `do_texto`: instrução e base. O que está escrito vale; a data e o intervalo valem também por partes ("24/12/2026" é "24/12" e
#   "dia 24"; "9h-18h" é "9h" e "18h"). O dia tirado de uma data nunca vale como hora.
# - `da_ferramenta`: a saída de um sistema. Em JSON, cada valor é lido sozinho, e o número pode ser dinheiro: o catálogo devolve 189.9, e
#   a fala diz "R$ 189,90". A hora com fuso vale também no fuso da conta: "18:00Z" é "15h" em São Paulo.
module Crm::MetaAds::ComentariosIa::Venda::Fontes
  DITOS = Crm::MetaAds::ComentariosIa::Venda::Ditos
  PEDACOS = Crm::MetaAds::ComentariosIa::Pedacos
  # Até quando "sexta, dia 2" se tira da data de hoje.
  DIAS = 14
  # O traço vai por último: no meio, o `tr` leria um intervalo.
  TRACOS = '–—-'.freeze

  module_function

  def do_texto(texto)
    lidos = DITOS.de(texto)
    soltos = PEDACOS.de(texto).reject { |pedaco| DITOS.endereco?(pedaco) }
    lidos + lidos.select(&:valor?).map(&:sem_moeda) + soltos.flat_map { |pedaco| por_partes(DITOS.numero(pedaco).to_s) }
  end

  def da_ferramenta(saida, fuso: nil)
    valores(saida).flat_map { |valor| do_texto(valor.to_s) + do_numero(valor) + no_fuso(valor, fuso) }
  end

  # O que a saída diz, valor por valor. Sem JSON, o texto inteiro.
  def valores(saida)
    folhas(JSON.parse(saida.to_s))
  rescue JSON::ParserError
    [saida.to_s]
  end

  # Do histórico, só as datas, também sem o ano: "10/12/2026 14:30" é "10/12". O valor e o site de outro dia não valem (Trechos).
  def datas(saida)
    numeros = valores(saida).flat_map { |valor| PEDACOS.de(valor.to_s) }.map { |pedaco| DITOS.numero(pedaco).to_s }
    numeros.select { |numero| numero.count('/') == 2 }.flat_map { |numero| por_partes(numero) }
  end

  def fuso(account)
    Crm::Timezone::Resolver.new(account: account).name_or_default
  end

  # O dia de hoje e os próximos, no fuso da conta.
  def do_calendario(account)
    hoje = Time.current.in_time_zone(fuso(account)).to_date
    (hoje..(hoje + DIAS)).flat_map { |dia| do_dia(dia) }
  end

  def folhas(dado)
    case dado
    when Hash then dado.values.flat_map { |valor| folhas(valor) }
    when Array then dado.flat_map { |valor| folhas(valor) }
    else [dado].compact
    end
  end

  def por_partes(numero)
    return do_iso(numero) if numero.first(10).count('-') == 2 && numero.first(4).exclude?('-')

    datas = numero.split('/')
    return [igual(datas.first(2).join('/')), igual(datas.first, :dia)] if datas.size > 1 && DITOS.so_numeros?(datas)

    com_tracos(numero.tr(TRACOS, ' ').split)
  end

  # "9h-18h" são dois números, e "16-12-2026", uma data.
  def com_tracos(partes)
    dia = data_de(partes)
    return do_dia(dia) if dia

    return [] unless partes.many?

    tipo = partes.any? { |parte| DITOS.numero(parte) && DITOS.hora?(parte) } ? :hora : :numero
    partes.filter_map { |parte| igual(parte, tipo) }
  end

  def data_de(partes)
    return unless partes.size == 3 && partes.last.length == 4 && DITOS.so_numeros?(partes)

    dia, mes, ano = partes.map(&:to_i)
    Date.new(ano, mes, dia) if Date.valid_date?(ano, mes, dia)
  end

  # "2026-12-24" e "2026-12-24T15:00:00-03:00".
  def do_iso(numero)
    do_dia(Date.iso8601(numero.first(10))) + [igual(numero[11, 5], :hora)].compact
  rescue Date::Error
    []
  end

  # Só a data com hora e fuso escritos: sem ele, a hora já é a da conta, e o `Time` a leria no fuso do servidor.
  def no_fuso(valor, fuso)
    return [] unless fuso && valor.is_a?(String) && Date._iso8601(valor)[:offset]

    hora = Time.iso8601(valor).in_time_zone(fuso)
    do_dia(hora.to_date) + [igual(hora.strftime('%H:%M'), :hora)]
  rescue ArgumentError
    []
  end

  def do_dia(dia)
    [igual("#{dia.day}/#{dia.month}/#{dia.year}"), igual("#{dia.day}/#{dia.month}"), igual(dia.day, :dia)]
  end

  def igual(numero, tipo = :numero)
    lido = DITOS.numero(numero.to_s)
    DITOS::Dito.new(tipo, DITOS.de_um_jeito_so(lido)) if lido
  end

  # 189.9 -> "189,90", "189.90", "R$ 189,90"…
  def do_numero(valor)
    numero = BigDecimal(valor.to_s, exception: false)
    return [] if numero.nil? || !numero.finite? || numero.negative?

    escritas(numero).flat_map do |escrito|
      [DITOS::Dito.new(:numero, escrito)] + DITOS::TODAS.map { |moeda| DITOS::Dito.new(:dinheiro, escrito, moeda) }
    end
  end

  def escritas(numero)
    inteiro, centavos = format('%.2f', numero).split('.')
    milhar = ActiveSupport::NumberHelper.number_to_delimited(inteiro, delimiter: '.')
    com_centavos = ["#{inteiro},#{centavos}", "#{milhar},#{centavos}", "#{inteiro}.#{centavos}"]
    centavos == '00' ? [inteiro, milhar, *com_centavos].uniq : com_centavos.uniq
  end
end
