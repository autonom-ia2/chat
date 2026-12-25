# FERIADO NACIONAL NO TURNO (#4087): o horário que os Primeiros passos montam só tem os dias da semana, e o agente
# prometia a equipe no Natal. Vai junto do "Agora", quando hoje ou um dos próximos dias é feriado
# (`Crm::Calendar::Holidays`, sem estadual nem municipal). O sistema não sabe se a empresa abre no feriado: quem lê isso no
# que o dono ou o site disseram é o modelo.
#
# Só para o agente que os Primeiros passos criaram, em conta no fuso do Brasil. nil nos demais.
module Autonomia::Agents::PromptParts::Feriado
  DIAS_A_FRENTE = 7
  NOMES = {
    'new_year' => 'Ano-Novo', 'tiradentes' => 'Tiradentes', 'labour_day' => 'Dia do Trabalho',
    'independence_day' => 'Independência', 'our_lady_aparecida' => 'Nossa Senhora Aparecida', 'all_souls_day' => 'Finados',
    'republic_day' => 'Proclamação da República', 'black_consciousness_day' => 'Consciência Negra', 'christmas' => 'Natal',
    'carnival_monday' => 'Carnaval', 'carnival_tuesday' => 'Carnaval', 'good_friday' => 'Sexta-feira Santa',
    'corpus_christi' => 'Corpus Christi'
  }.freeze
  REGRA = 'Se o que você sabe da empresa diz que ela atende em feriado, siga o horário dela. Se não diz, conte o feriado como ' \
          'fora do horário: não prometa a equipe nesse dia nem diga que a empresa está fechada, porque isso você não sabe. A ' \
          'volta é o próximo dia de atendimento que não é feriado. Cite o feriado só quando disser quando a equipe volta ' \
          'ou se a pessoa perguntar, nunca em toda resposta.'.freeze

  module_function

  def vale?(agent)
    agent.present? && agent.config.to_h.key?(::Onboarding::Montagem::Montador::MARCA) && no_brasil?(agent.account)
  end

  # -> "Feriado nacional: sexta-feira, 25/12 (Natal). Se o que você sabe…", ou nil.
  def texto(agent, agora: Time.current)
    return unless vale?(agent)

    hoje = agora.in_time_zone(fuso(agent.account)).to_date
    dias = (hoje..(hoje + DIAS_A_FRENTE)).filter_map { |dia| por_extenso(dia) }
    "Feriado nacional: #{dias.join('; ')}. #{REGRA}" if dias.any?
  end

  def por_extenso(dia)
    nome = NOMES[::Crm::Calendar::Holidays.name_for(dia)]
    "#{::Autonomia::Agents::PromptParts::Agora::DIAS_DA_SEMANA[dia.wday]}, #{dia.strftime('%d/%m')} (#{nome})" if nome
  end

  def fuso(account)
    ::Crm::Timezone::Resolver.new(account: account).zone_or_default
  end

  def no_brasil?(account)
    TZInfo::Country.get('BR').zone_identifiers.include?(fuso(account).tzinfo.canonical_identifier)
  end
end
