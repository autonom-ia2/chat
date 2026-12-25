# O período das leituras de `v2/` (a tela Relatórios, #4082). A plataforma o recebe em segundos desde 1970, conta que um modelo
# erra; aqui o Guia diz o dia (AAAA-MM-DD), e ele vira a meia-noite no fuso da conta, como na tela. `until` inclui o dia dito.
module Autonomia::Guide::PeriodoDosRelatorios
  COMECO = "#{::Autonomia::Guide::Rotas::V2}/".freeze

  module_function

  def preencher(recurso, enviados, conta)
    return enviados unless recurso.start_with?(COMECO)

    fuso = Filters::DateFilterHelper.fuso_da_conta(conta)
    { 'timezone_offset' => (fuso.now.utc_offset / 3600.0).to_s }
      .merge(enviados)
      .merge({ 'since' => segundos(enviados['since'], fuso), 'until' => segundos(enviados['until'], fuso, mais: 1) }.compact)
  end

  # -> os segundos, ou nil quando não é um dia: aí vai o que veio.
  def segundos(dia, fuso, mais: 0)
    (Date.iso8601(dia.to_s) + mais).in_time_zone(fuso).to_i.to_s if dia.to_s.include?('-')
  rescue Date::Error
    nil
  end
end
