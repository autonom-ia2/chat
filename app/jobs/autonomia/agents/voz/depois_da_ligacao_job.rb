# O turno de depois da ligação com a agente de voz (#3606 C1/C4/E4; o que ele diz e quando: Voz::DepoisDaLigacao).
#
# A ORDEM:
#   1. a fala já saiu (outra passada chegou antes, ou um job morreu depois de falar): não fala de novo, e o E4 que
#      faltou acontece;
#   2. nada a dizer (sem combinado, sem mensagem segurada, não caiu): não fala;
#   3. turno do cliente em curso (uma mensagem que chegou logo depois da ligação): espera, com teto;
#   4. elegibilidade (o mesmo agente da ligação ainda responde a conversa), o mesmo número e janela de resposta do canal:
#      sem uma delas não fala; se o cliente ficou sem resposta, a equipe é avisada com nota;
#   5. fala: o turno de evento (Operate::ResponderDepoisDaLigacao).
#   6. E4: o combinado que depende da equipe vai para a Atribuição, com a nota "Combinado na ligação: …", depois da fala
#      (sem a flag `agente_so_informa`, chamar a equipe passa a conversa, e o agente não falaria mais). Na mesma nota, a
#      ferramenta da ligação sem retorno (#3642 A1): o pedido sem confirmação, que a equipe confere antes de fazer de
#      novo, e a consulta que não respondeu, falhou ou (com o turno sem falar) não foi mandada, que a equipe responde.
#      Nada a chama de novo. A conversa que tinha dona no toque (C6) fica com ela: a nota a menciona, sem a Atribuição.
#
# FALHA DO TURNO (IA falhou, resposta vazia): UMA nova tentativa, com espera; falhou de novo e o cliente ficou sem
# resposta, a equipe é avisada com nota. Nunca frase pronta ao cliente (R19). Uma passada por vez (TRAVA).
class Autonomia::Agents::Voz::DepoisDaLigacaoJob < ApplicationJob
  queue_as :medium

  DepoisDaLigacao = Autonomia::Agents::Voz::DepoisDaLigacao
  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig
  ESPERA_DA_NOVA_TENTATIVA = 30.seconds
  # `destino_mudou` (#4147): a nova tentativa vê o número novo, e a equipe é chamada (`impedimento`).
  FALHAS = %w[ia_falhou vazio falhou destino_mudou].freeze
  FALOU = %w[falou ja_falou].freeze
  TRAVA = 3.minutes.to_i
  # O pedido que a voz não conseguiu fazer (Waha::Ligacoes::Ia::EsperaDoApoio::NAO_FEITA, no overlay).
  NAO_FEITA = 'consulta_da_ligacao'.freeze
  # As quatro ferramentas que só existem na voz: o nome delas na nota da equipe vem do i18n (#3759).
  NOMES_DA_VOZ = Autonomia::Agents::Voz::Ferramentas::DA_VOZ.pluck(:name).freeze

  def perform(call_id, adiamentos = 0, tentativa = 0)
    call = Call.find_by(id: call_id)
    return if call.nil?

    depois = DepoisDaLigacao.new(call)
    return Rails.logger.warn("[voz] turno de depois sem agente call=#{call.id}") if depois.agent.nil?
    return unless travar(call.id)

    begin
      seguir(depois, adiamentos.to_i, tentativa.to_i)
    ensure
      Redis::Alfred.delete(trava(call.id))
    end
  end

  private

  def seguir(depois, adiamentos, tentativa)
    # O resumo (e o `falta_enviar` e o `ficou_por_fazer` dele, #3759) pode ter ficado pronto depois que o job carregou a ligação.
    depois.call.reload
    return if depois.encerrado?
    return terminar(depois, 'ja_falou') if depois.publicado?
    return sem_nada_a_dizer(depois) unless depois.tem_o_que_dizer?
    return adiar(depois, adiamentos, tentativa) if turno_do_cliente_em_curso?(depois.conversation, adiamentos)

    agent_inbox = vinculo(depois)
    return terminar(depois, 'inelegivel', sem_resposta: true) if agent_inbox.nil?

    impedimento = impedimento(depois)
    return terminar(depois, impedimento, sem_resposta: true) if impedimento

    falar(depois, agent_inbox, adiamentos, tentativa)
  end

  # #4147: o que a ligação deixou por mandar é de quem ligou. A ficha que mudou de número depois dela, e em que o agente mostrou seguro,
  # entrega a outra pessoa.
  def impedimento(depois)
    return 'mudou_de_numero' if Carteira::CorteDoHistorico.depois_de?(depois.call.created_at, depois.conversation)

    'fora_da_janela' unless depois.conversation.can_reply_automatically?
  end

  def falar(depois, agent_inbox, adiamentos, tentativa)
    resultado = ::Autonomia::Agents::Operate::ResponderDepoisDaLigacao.new(conversation: depois.conversation,
                                                                           agent_inbox: agent_inbox, evento: depois).perform
    return terminar(depois, resultado.message ? 'falou' : 'calou_na_hora_de_postar') if resultado.status == :replied
    return terminar(depois, resultado.error.presence || 'silencio') unless FALHAS.include?(resultado.error)
    return terminar(depois, 'falhou', sem_resposta: true) if tentativa.positive?

    depois.marcar!(DepoisDaLigacao::PEDIDO)
    self.class.set(wait: ESPERA_DA_NOVA_TENTATIVA).perform_later(depois.call.id, adiamentos, tentativa + 1)
  end

  # A equipe chamada quando precisa, e depois o desfecho: o combinado que depende dela (E4), ou o cliente que ficou sem
  # resposta escrita (o agente não pôde falar). Nesta ordem, um job que morre no meio deixa o pedido em aberto, e a
  # varredura o retoma: a fala já publicada vira 'ja_falou', e a equipe é chamada uma vez (EQUIPE, e a nota que já está
  # na conversa não sai de novo). A nota que não entrou deixa o pedido em aberto, e a varredura tenta de novo.
  # Sem a fala publicada (`calou`), o resultado tardio que chegou também não foi mandado: a equipe responde.
  # O resumo que ficou pronto enquanto o turno falava (Codex, #3759) não achou o turno parado: conferido aqui, depois do
  # desfecho, o que ele achou vai para a equipe (DepoisDaLigacao.resumo_pronto!).
  def terminar(depois, desfecho, sem_resposta: false)
    calou = FALOU.exclude?(desfecho)
    chamada = chamar_a_equipe_se_precisa(depois, sem_resposta, calou)
    return Rails.logger.warn("[voz] turno de depois: nota da equipe não entrou call=#{depois.call.id}") if chamada == false

    depois.marcar!(desfecho)
    DepoisDaLigacao.resumo_pronto!(depois.call.reload) unless calou
  end

  # true/false (a nota entrou ou não), nil quando não precisa chamar.
  def chamar_a_equipe_se_precisa(depois, sem_resposta, calou)
    return if depois.equipe_chamada?

    partes = motivos_da_equipe(depois, sem_resposta, calou)
    return dona_avisada(depois) if partes.empty? && depois.depende_da_equipe?

    chamar_equipe(depois, partes) if partes.any?
  end

  # [[chave do i18n, valores], ...]. O combinado com dona (C6) já está na nota para ela; a ferramenta sem confirmação,
  # não: essa vem para a equipe mesmo assim.
  def motivos_da_equipe(depois, sem_resposta, calou)
    partes = []
    if depois.depende_da_equipe?
      partes << ['combinado', { combinado: depois.combinado }] unless dona_do_toque?(depois)
    elsif sem_resposta && depois.pendentes.any?
      partes << ['sem_resposta', { agente: depois.agent.name }]
    end
    partes + motivos_das_ferramentas(depois, calou)
  end

  # O pedido que a voz prometeu por escrito e não conseguiu (#3759) tem frase própria: não é uma ferramenta. O que ela
  # disse que mandou e não saiu (o resumo, `falta_enviar`) vai para a equipe sempre: o turno de depois manda quando a
  # ferramenta roda nele, e a equipe confere quando não roda (a agente diz à pessoa que a equipe manda). O mesmo com o que
  # ela ficou de fazer e não fez (`ficou_por_fazer`).
  def motivos_das_ferramentas(depois, calou)
    pedidos = depois.pedidos_incertos
    sem_retorno = depois.consultas_sem_retorno(calou: calou)
    consultas = sem_retorno - [NAO_FEITA]
    agente = depois.agent.name
    [(['ferramenta_pedido_incerto', { agente: agente, ferramentas: nomes(depois, pedidos) }] if pedidos.any?),
     (['ferramenta_sem_retorno', { agente: agente, ferramentas: nomes(depois, consultas) }] if consultas.any?),
     (['pedido_sem_retorno', { agente: agente }] if sem_retorno.include?(NAO_FEITA) && !depois.ficou_por_fazer),
     (['falta_enviar', { agente: agente, o_que: depois.falta_enviar }] if depois.falta_enviar),
     (['ficou_por_fazer', { agente: agente, o_que: depois.ficou_por_fazer }] if depois.ficou_por_fazer)].compact
  end

  # A nota é para a equipe: o nome que ela reconhece, não o que o modelo chama (#3759). As quatro da voz têm nome no i18n;
  # a do dono, o que ele deu na tela; a pronta do sistema (a cotação do contratado), o dela. Apagada ou renomeada depois
  # da ligação, cai no nome técnico legível.
  def nomes(depois, ferramentas)
    locale = depois.conversation.account.locale
    ferramentas.map { |nome| nome_da_ferramenta(depois.agent, nome, locale) }.join(', ')
  end

  def nome_da_ferramenta(agent, nome, locale)
    return I18n.t("autonomia.voz.depois_da_ligacao.ferramentas.#{nome}", locale: locale) if NOMES_DA_VOZ.include?(nome)

    agent.tools.find_by(slug: nome)&.name.presence || Autonomia::Agents::Tools::Registry.find(nome)&.tool_name ||
      nome.to_s.humanize
  end

  # #3606 C6: a conversa tinha dona quando o cliente ligou. A nota para ela (Waha::Ligacoes::NotaParaADona) já leva o
  # combinado e a menciona: a conversa fica com ela, sem outra nota nem a passagem para a Atribuição.
  def dona_do_toque?(depois)
    Waha::Ligacoes::NotaParaADona.dona(depois.call).present?
  end

  def dona_avisada(depois)
    depois.equipe_chamada!
    true
  end

  def chamar_equipe(depois, partes)
    conversa = depois.conversation
    nota = I18n.with_locale(conversa.account.locale) do
      partes.map { |chave, valores| I18n.t("autonomia.voz.depois_da_ligacao.#{chave}", **valores) }.join("\n")
    end
    if depois.anotada?(nota)
      depois.equipe_chamada!
      return true
    end
    return anotar_para_a_dona(depois, nota) if para_a_dona?(depois, partes)

    avisou, anotou = Autonomia::Agents::Voz::AvisoAEquipe.avisar_e_anotar(agent: depois.agent, conversation: conversa,
                                                                          reason: 'human_requested', nota: nota)
    Rails.logger.info("[voz] turno de depois chamou a equipe call=#{depois.call.id} motivo=#{partes.map(&:first).join('+')} " \
                      "avisou=#{avisou} anotou=#{anotou}")
    return false unless anotou

    depois.equipe_chamada!
    true
  end

  # Sem o cliente sem resposta (esse vai para a equipe), o que a conversa com dona no toque precisa fica com ela.
  def para_a_dona?(depois, partes)
    partes.none? { |chave, _| chave == 'sem_resposta' } && dona_do_toque?(depois)
  end

  # #3606 C6: a conversa fica com a dona, e a nota a menciona.
  def anotar_para_a_dona(depois, nota)
    dona = Waha::Ligacoes::NotaParaADona.dona(depois.call)
    Autonomia::Automacao::Nota.criar(conversa: depois.conversation, texto: nota, pessoas: [dona], marca: {})
    Rails.logger.info("[voz] turno de depois anotou para a dona call=#{depois.call.id}")
    depois.equipe_chamada!
    true
  end

  # O resumo que ficou pronto entre a leitura e o desfecho (#3759) não se perde: com o que ele achou, o turno é pedido
  # de novo (o resumo que fica pronto depois pede ele mesmo, Waha::Ligacoes::Resumo).
  def sem_nada_a_dizer(depois)
    terminar(depois, 'nada_a_dizer')
    DepoisDaLigacao.resumo_pronto!(depois.call.reload)
  end

  # O vínculo que pode falar AGORA e que é do agente da ligação. nil senão.
  def vinculo(depois)
    agent_inbox = ::Autonomia::Agents::Operate.eligible_agent_inbox(depois.conversation.reload)
    agent_inbox if agent_inbox && agent_inbox.autonomia_agent_id == depois.agent.id
  end

  def turno_do_cliente_em_curso?(conversation, adiamentos)
    return false if adiamentos >= AsyncConfig::MAX_DEPENDENCY_DEFERRALS

    ::Autonomia::Agents::Operate::TurnoEmCurso.em_curso?(conversation.id) ||
      ::Autonomia::Agents::Operate::FalaEmCurso.ocupada_por_outro?(conversation.id, nil)
  end

  # O pedido renova a hora: a varredura não o toma por parado enquanto ele espera o turno do cliente.
  def adiar(depois, adiamentos, tentativa)
    depois.marcar!(DepoisDaLigacao::PEDIDO)
    self.class.set(wait: AsyncConfig::PUBLISH_DEFER_SECONDS.seconds).perform_later(depois.call.id, adiamentos + 1, tentativa)
  end

  def travar(call_id)
    Redis::Alfred.set(trava(call_id), 1, nx: true, ex: TRAVA)
  end

  def trava(call_id)
    "voz:depois_da_ligacao:#{call_id}"
  end
end
