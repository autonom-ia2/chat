# O horário da empresa no primeiro acesso (#4087). Ele nasce antes do WhatsApp, e o horário do sistema é da caixa: fica
# guardado na `Ficha` e vai para a caixa quando ela conectar (`na_caixa!`).
#
# Formato: { 'do_site' => true, 'dias' => [{ 'dia' => 0..6, 'fechado' =>, 'abre' => '08:00', 'fecha' => '18:00' }] }
class Onboarding::Montagem::Horario
  FIM_DO_DIA = [23, 59].freeze

  def initialize(dados)
    @dados = dados.to_h
  end

  def valido?
    dias.pluck('dia').sort == (0..6).to_a && dias.all? { |dia| dia['fechado'] || horas_que_servem?(dia) }
  end

  # Como WorkingHour espera. Quem fecha de madrugada fica aberto até o fim do dia: a caixa não passa da meia-noite.
  def para_a_caixa
    dias.map do |dia|
      next { 'day_of_week' => dia['dia'], 'closed_all_day' => true, 'open_all_day' => false } if dia['fechado']

      abre, fecha = horas(dia)
      fecha = FIM_DO_DIA unless (abre <=> fecha).negative?
      { 'day_of_week' => dia['dia'], 'closed_all_day' => false, 'open_all_day' => false, 'open_hour' => abre[0], 'open_minutes' => abre[1],
        'close_hour' => fecha[0], 'close_minutes' => fecha[1] }
    end
  end

  def na_caixa!(inbox)
    return unless valido?

    inbox.transaction do
      para_a_caixa.each { |dia| inbox.working_hours.find_by!(day_of_week: dia['day_of_week']).update!(dia) }
      inbox.update!(working_hours_enabled: true)
    end
  end

  def igual_ao_da?(inbox)
    da_caixa = inbox.working_hours.index_by(&:day_of_week)
    valido? && para_a_caixa.all? { |dia| da_caixa[dia['day_of_week']]&.attributes.to_h.slice(*dia.keys) == dia }
  end

  # "segunda-feira: 08:00 às 18:00; domingo: fechado", para a instrução do agente.
  def por_extenso
    nomes = I18n.t('onboarding.montagem.dias')
    dias.sort_by { |dia| (dia['dia'] - 1) % 7 }.map do |dia|
      quando = dia['fechado'] ? I18n.t('onboarding.montagem.fechado') : I18n.t('onboarding.montagem.aberto', abre: dia['abre'], fecha: dia['fecha'])
      "#{nomes[dia['dia']]}: #{quando}"
    end.join('; ')
  end

  private

  def dias
    Array(@dados['dias'])
  end

  # "18:00" às "01:00" vale: fecha na madrugada seguinte.
  def horas_que_servem?(dia)
    abre, fecha = horas(dia)
    abre.present? && fecha.present? && abre != fecha
  end

  def horas(dia)
    [hora(dia['abre']), hora(dia['fecha'])]
  end

  # "08:30" -> [8, 30]; "24:00", que o site escreve para a meia-noite, é o último minuto do dia. Outra coisa é nil.
  def hora(texto)
    horas, minutos = texto.to_s.split(':', 2).map { |parte| Integer(parte, 10, exception: false) }
    return FIM_DO_DIA if horas == 24 && minutos.to_i.zero?

    [horas, minutos] if (0..23).cover?(horas) && (0..59).cover?(minutos)
  end
end
