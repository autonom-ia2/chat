# O HORÁRIO DA EQUIPE (as pessoas) que a corretora escolhe para o agente (#3505): quando alguém da equipe pode assumir
# a conversa que o agente passa. É outro horário que o do agente ("Quando ele atende", `response_window`, que segue a
# caixa) e que o da caixa: a corretora diz quando as pessoas dela atendem.
#
# Os dias vêm no formato do `working_hours` da caixa (`day_of_week`, `closed_all_day`, `open_all_day`, `open_hour`,
# `open_minutes`, `close_hour`, `close_minutes`), o mesmo que a tela já monta para a caixa (`horarioDoCanal.js`).
# `conferir` limpa e valida sem regex; a instância responde como o `Operate::HorarioDaCaixa` (`aberta_agora`,
# `proxima_abertura`, `local`), para o aviso do turno (`EsperaForaDoHorario`) usar qualquer um dos dois. Escreve o
# horário para a instrução (`texto_para_a_instrucao`), que muda só quando a corretora muda o horário, e a situação de
# agora para o contexto do turno (`contexto_do_turno`): na instrução, ela mudaria o texto (e o hash que a Ficha de
# desempenho compara) a cada abertura e fechamento. Fuso: o da conta.
# Quem guarda: o contratado (`config['contratado']['horario_equipe']`) e, desde #3518, a Lia, nas escolhas da corretora
# (`config['agente_de_cotacao']['horario_equipe']`).
class Autonomia::Agents::HorarioDaEquipe
  CHAVE = 'horario_equipe'.freeze
  NOMES = %w[domingo segunda terça quarta quinta sexta sábado].freeze
  # A semana como a corretora lê: de segunda a domingo.
  ORDEM = [1, 2, 3, 4, 5, 6, 0].freeze
  ULTIMO_MINUTO = (23 * 60) + 59
  NAO_INFORMADO = 'não informado'.freeze

  # -> os 7 dias limpos (fechado, o dia todo, ou abre e fecha em minutos), ou nil quando o horário não vale: algum dia
  # repetido ou fora de 0..6, hora fora do dia, fecha antes de abrir, ou nenhum dia aberto.
  def self.conferir(linhas)
    return unless linhas.is_a?(Array)

    dias = linhas.map { |linha| dia_limpo(linha) }
    return unless dias.all? && dias.pluck('day_of_week').uniq.size == dias.size

    semana_com_dia_aberto(dias)
  end

  # -> o horário guardado no agente (o contratado ou a Lia), ou nil (ninguém escolheu ainda).
  def self.do_agente(agent)
    guardado = ::Autonomia::Agents::Contratados.marca(agent) ||
               ::Autonomia::Insurance::QuoteAgent::Escolhas.da_lia(agent)
    de(guardado&.dig(CHAVE), agent.account)
  end

  # -> o horário destas linhas (guardadas em qualquer agente: o contratado, a Lia), no fuso da conta, ou nil quando
  # não há horário que valha.
  def self.de(linhas, account)
    dias = conferir(linhas)
    dias && new(dias, fuso: ::Autonomia::FerramentasProntas.fuso_da_conta(account))
  end

  # O texto da variável da instrução: o horário, ou "não informado".
  def self.texto_do_agente(agent)
    do_agente(agent)&.texto_para_a_instrucao || NAO_INFORMADO
  end

  # A linha do contexto do turno com a situação da equipe agora, ou nil sem horário escolhido.
  def self.contexto_do_turno(agent)
    do_agente(agent)&.situacao_agora
  end

  def self.dia_limpo(linha)
    return unless linha.is_a?(Hash)

    linha = linha.stringify_keys
    numero = inteiro(linha['day_of_week'])
    return unless numero&.between?(0, 6)
    return fechado(numero) if sim?(linha['closed_all_day'])
    return aberto(numero, 0, ULTIMO_MINUTO, dia_todo: true) if sim?(linha['open_all_day'])

    com_horas(numero, linha)
  end

  def self.com_horas(numero, linha)
    abre = minuto(linha['open_hour'], linha['open_minutes'])
    fecha = minuto(linha['close_hour'], linha['close_minutes'])
    aberto(numero, abre, fecha, dia_todo: false) if abre && fecha && fecha > abre
  end

  # Os 7 dias (o que não veio, fechado), ou nil sem nenhum dia aberto.
  def self.semana_com_dia_aberto(dias)
    semana = (0..6).map { |numero| dias.find { |dia| dia['day_of_week'] == numero } || fechado(numero) }
    semana if semana.any? { |dia| !dia['closed_all_day'] }
  end

  def self.minuto(hora, minutos)
    hora = inteiro(hora)
    minutos = inteiro(minutos)
    return unless hora&.between?(0, 23) && minutos&.between?(0, 59)

    (hora * 60) + minutos
  end

  def self.inteiro(valor)
    return valor if valor.is_a?(Integer)

    Integer(valor.to_s, 10, exception: false)
  end

  def self.sim?(valor) = ActiveModel::Type::Boolean.new.cast(valor) == true

  def self.fechado(numero)
    { 'day_of_week' => numero, 'closed_all_day' => true, 'open_all_day' => false,
      'open_hour' => 0, 'open_minutes' => 0, 'close_hour' => 0, 'close_minutes' => 0 }
  end

  def self.aberto(numero, abre, fecha, dia_todo:)
    { 'day_of_week' => numero, 'closed_all_day' => false, 'open_all_day' => dia_todo,
      'open_hour' => abre / 60, 'open_minutes' => abre % 60, 'close_hour' => fecha / 60, 'close_minutes' => fecha % 60 }
  end
  private_class_method :dia_limpo, :com_horas, :semana_com_dia_aberto, :minuto, :inteiro, :sim?, :fechado, :aberto

  attr_reader :fuso

  # `dias`: a saída de `conferir`. `fuso`: ActiveSupport::TimeZone.
  def initialize(dias, fuso:, agora: Time.current)
    @dias = dias
    @fuso = fuso
    @agora = agora
  end

  def local
    @local ||= @agora.in_time_zone(@fuso)
  end

  # true/false; nunca nil (há sempre um dia aberto).
  def aberta_agora
    minuto_agora = (local.hour * 60) + local.min
    intervalo(local.wday)&.cover?(minuto_agora) || false
  end

  # A próxima abertura depois de agora, no fuso da conta (dentro de 7 dias há sempre uma).
  def proxima_abertura
    (0..7).each do |dias|
      dia = local.to_date + dias
      faixa = intervalo(dia.wday)
      next if faixa.nil?

      abre = @fuso.local(dia.year, dia.month, dia.day, faixa.first / 60, faixa.first % 60)
      return abre if abre > @agora
    end
    nil
  end

  # "segunda a sexta, das 09:00 às 18:00; sábado, das 09:00 às 12:00 (no fuso da conta)".
  def texto_para_a_instrucao
    "#{dias_por_extenso} (no fuso da conta)"
  end

  # Com a equipe fora do horário, diz quando ela volta, pelo mesmo texto do aviso do turno (`EsperaForaDoHorario.quando`).
  def situacao_agora
    situacao = if aberta_agora
                 'a equipe está no horário de atendimento.'
               else
                 "a equipe está fora do horário de atendimento e volta #{
                   ::Autonomia::Agents::Operate::EsperaForaDoHorario.quando(proxima_abertura, local)}."
               end
    "HORÁRIO DA EQUIPE NESTE TURNO: #{situacao}"
  end

  def dias_por_extenso
    grupos.map { |numeros, dia| "#{nomes(numeros)}, #{horas(dia)}" }.join('; ')
  end

  private

  # O intervalo aberto do dia, em minutos, sem o minuto de fechar (às 18:00 já fechou); fechar às 23:59 vai até a
  # meia-noite. nil no dia fechado.
  def intervalo(wday)
    dia = @dias[wday]
    return if dia['closed_all_day']

    fecha = (dia['close_hour'] * 60) + dia['close_minutes']
    ((dia['open_hour'] * 60) + dia['open_minutes'])...(fecha == ULTIMO_MINUTO ? 1440 : fecha)
  end

  # Dias abertos em sequência (de segunda a domingo) com as mesmas horas viram um grupo só.
  def grupos
    ORDEM.reject { |numero| @dias[numero]['closed_all_day'] }.each_with_object([]) do |numero, lista|
      anterior = lista.last
      if anterior && ORDEM.index(anterior.first.last) + 1 == ORDEM.index(numero) && mesmas_horas?(anterior.last, @dias[numero])
        anterior.first << numero
      else
        lista << [[numero], @dias[numero]]
      end
    end
  end

  def mesmas_horas?(dia, outro)
    dia.except('day_of_week') == outro.except('day_of_week')
  end

  def nomes(numeros)
    return NOMES[numeros.first] if numeros.one?
    return "#{NOMES[numeros.first]} e #{NOMES[numeros.last]}" if numeros.size == 2

    "#{NOMES[numeros.first]} a #{NOMES[numeros.last]}"
  end

  def horas(dia)
    return 'o dia todo' if dia['open_all_day']

    "das #{format('%<h>02d:%<m>02d', h: dia['open_hour'], m: dia['open_minutes'])} às " \
      "#{format('%<h>02d:%<m>02d', h: dia['close_hour'], m: dia['close_minutes'])}"
  end
end
