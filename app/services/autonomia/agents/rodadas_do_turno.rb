# AS RODADAS DE FERRAMENTA DO TURNO (#2918): uma função só para o atendimento (`Operate::Responder`), o Testar
# (`Playground`) e o Copiloto (`Copilot`). Régua do Rodrigo: o que o dono testa é o que o cliente recebe.
#
# A ordem: as do principal com ajudante (tema 14, #1434: 6); as do agente com pronta no turno (as do Experimente, 3,
# `FerramentasProntas.rodadas`); as do contratado cujo modelo as diz (#3273, `Contratados.rodadas`: 3 no Justos, com
# uma escrita por turno); e a regra de sempre (`QuoteAgent::Builder.rodadas_do_turno`: 6 na Lia, 1 nos demais).
# A Lia nunca tem ajudante, pronta no turno nem marca de contratado (as três devolvem nil para ela), então a regra dela
# vale inteira.
#
# O contratado com rodadas e ajudante ligado (nada barra o vínculo: ele é `sdr`) fica com as 6 rodadas e o prazo do
# ajudante, mas NUNCA perde a uma escrita por turno do modelo dele: as ferramentas dele escrevem na seguradora (PUT,
# convert), e um texto injetado pelo cliente não pode repeti-las no mesmo turno (#3273, R-P21, R-J4).
#
# A MEMÓRIA SOB DEMANDA (#3824): com `consultar_historico` no catálogo, a regra de sempre passa de 1 para 2 rodadas,
# com uma escrita por turno: a primeira consulta o histórico, a segunda ainda pode usar o que ele trouxe (a agenda, a
# cotação). Quem já tem mais rodadas (ajudante, pronta, contratado, Lia) fica como está: a Lia (PR 2b) segue com as 6
# dela, sem a regra de uma escrita, que ela nunca teve.
#
# OS SEGUROS DO CLIENTE (#4030): 4 rodadas, com a mesma uma escrita. A consulta vazia que responde "peça o CPF" ainda pode ser
# refeita com o CPF que o cliente acabou de mandar, quem tem mais de um seguro ainda ouve as coberturas do que perguntou, e o que não
# está nelas ainda é procurado no texto da apólice (#4184).
module Autonomia::Agents::RodadasDoTurno
  COM_CONSULTA = { max_rodadas: 2, max_segundos: nil, uma_escrita_por_turno: true }.freeze
  COM_SEGUROS = COM_CONSULTA.merge(max_rodadas: 4).freeze

  module_function

  # -> kwargs para o `Answerer` (`max_rodadas`, `max_segundos` e, quando vale, `uma_escrita_por_turno`).
  def para(agent)
    ajudante = ::Autonomia::Agents::Ajudantes.rodadas(agent)
    contratado = ::Autonomia::Agents::Contratados.rodadas(agent)
    return ajudante.merge(contratado.slice(:uma_escrita_por_turno)) if ajudante && contratado

    ajudante || ::Autonomia::FerramentasProntas.rodadas(agent) || contratado || com_consulta(agent) ||
      ::Autonomia::Insurance::QuoteAgent::Builder.rodadas_do_turno(agent)
  end

  # A flag da conta primeiro: sem ela (a maioria), o catálogo nem é montado.
  def com_consulta(agent)
    return if sem_agente_ou_lia?(agent)

    ligadas = ::Autonomia::Agents::Tools::Registry::PELA_FLAG.select { |consulta| consulta.ligada?(agent.account) }
    return if ligadas.empty?

    dela = ligadas.map(&:slug) & Array(agent.ferramentas_nativas)
    return COM_SEGUROS.dup if dela.include?(::Autonomia::Agents::Tools::Native::SegurosDoCliente::SLUG)

    COM_CONSULTA.dup if dela.any?
  end

  def sem_agente_ou_lia?(agent) = agent.nil? || agent.agent_type == 'insurance_quote'
  private_class_method :sem_agente_ou_lia?
end
