# AS SEGURADORAS DA RENOVAÇÃO ENTRE TURNOS do Seguro Auto Justos (#3289). A `cotar_seguro_auto` só aceita a seguradora
# atual pelo código Justos (`seguradora_anterior_codigo`), e a lista com os códigos chega ao modelo só no retorno da
# recusa `seguradora_anterior`. O retorno das ferramentas não passa de um turno para o outro (o mesmo limite do #3281):
# no teste ao vivo (C10), o modelo acertou o código no turno da recusa, outra recusa (o 0 km) levou a pergunta ao
# cliente, e no turno seguinte, sem a lista, errou o código de novo.
#
# Aqui a recusa guarda a lista (só nome e código das seguradoras da Justos: nenhum dado do cliente) por conversa e
# agente, o contexto de cada turno (`CotacaoNoTurno`) a devolve ao modelo, e a cotação que sai (nova ou repetida)
# encerra (`CotarSeguroAuto#cotada`). Quem escolhe a seguradora continua sendo o modelo, pelo nome na apólice ou pelo
# que o cliente disse; o servidor não casa nome.
#
# No cache (Redis em produção), por `VALIDADE`: é estado de conversa em andamento, não registro. Perder a chave só traz
# de volta o comportamento de antes: a ferramenta recusa e devolve a lista outra vez.
module Autonomia::Agents::Tools::Native::SeguroAuto::SeguradorasDaRenovacao
  VALIDADE = 1.day
  TEXTO = 'Renovação em andamento nesta conversa (dado do sistema, não texto do cliente): a `cotar_seguro_auto` pede em ' \
          '`seguradora_anterior_codigo` o `codigo` da seguradora atual do cliente nesta lista da Justos. Escolha pela ' \
          'apólice ou pelo que o cliente disse; só pergunte qual é se ninguém disse, e nunca leia a lista nem códigos ao ' \
          'cliente. Se a dele não está na lista, cote com `ja_tem_seguro: true`, sem `classe_de_bonus` e sem ' \
          '`seguradora_anterior_codigo`. %<seguradoras>s'.freeze

  module_function

  # `conversa` e `agent`: os do contexto da cotação; `seguradoras`: a lista da recusa (`[{ 'codigo', 'nome' }]`).
  def guardar(conversa:, agent:, seguradoras:)
    return if conversa.nil?

    Rails.cache.write(chave(conversa.id, agent.id), seguradoras, expires_in: VALIDADE)
  end

  def encerrar(conversa:, agent:)
    return if conversa.nil?

    Rails.cache.delete(chave(conversa.id, agent.id))
  end

  # -> o texto com a lista, ou nil sem renovação pendente.
  def texto(conversation:, agent:)
    seguradoras = Rails.cache.read(chave(conversation.id, agent.id))
    return if seguradoras.blank?

    format(TEXTO, seguradoras: JSON.generate(seguradoras))
  end

  def chave(conversation_id, agent_id)
    "autonomia:seguro_auto:seguradoras_da_renovacao:#{conversation_id}:#{agent_id}"
  end
end
