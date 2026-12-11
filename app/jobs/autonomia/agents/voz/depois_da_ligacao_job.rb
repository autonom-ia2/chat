# O turno de depois da ligação com a agente de voz (#3606 C1/C4/E4; o que ele diz e quando: Voz::DepoisDaLigacao).
#
# A ORDEM:
#   1. a fala já saiu (outra passada chegou antes, ou um job morreu depois de falar): não fala de novo, e o E4 que
#      faltou acontece;
#   2. nada a dizer (sem combinado, sem mensagem segurada, não caiu): não fala;
#   3. turno do cliente em curso (uma mensagem que chegou logo depois da ligação): espera, com teto;
#   4. elegibilidade (o mesmo agente da ligação ainda responde a conversa) e janela de resposta automática do canal:
#      sem uma delas não fala; se o cliente ficou sem resposta, a equipe é avisada com nota;
#   5. fala: o turno de evento (Operate::ResponderDepoisDaLigacao).
#   6. E4: o combinado que depende da equipe vai para a Atribuição, com a nota "Combinado na ligação: …", depois da fala
#      (sem a flag `agente_so_informa`, chamar a equipe passa a conversa, e o agente não falaria mais). Na mesma nota, a
#      ferramenta que não respondeu até o fim da ligação (#3642 A1, DepoisDaLigacao#sem_confirmacao): a equipe confere,
#      e nada a chama de novo.
#
# FALHA DO TURNO (IA falhou, resposta vazia): UMA nova tentativa, com espera; falhou de novo e o cliente ficou sem
# resposta, a equipe é avisada com nota. Nunca frase pronta ao cliente (R19). Uma passada por vez (TRAVA).
class Autonomia::Agents::Voz::DepoisDaLigacaoJob < ApplicationJob
  queue_as :medium

  DepoisDaLigacao = Autonomia::Agents::Voz::DepoisDaLigacao
  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig
  ESPERA_DA_NOVA_TENTATIVA = 30.seconds
  FALHAS = %w[ia_falhou vazio falhou].freeze
  TRAVA = 3.minutes.to_i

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
    return if depois.encerrado?
    return terminar(depois, 'ja_falou') if depois.publicado?
    return terminar(depois, 'nada_a_dizer') unless depois.tem_o_que_dizer?
    return adiar(depois, adiamentos, tentativa) if turno_do_cliente_em_curso?(depois.conversation, adiamentos)

    agent_inbox = vinculo(depois)
    return terminar(depois, 'inelegivel', sem_resposta: true) if agent_inbox.nil?
    return terminar(depois, 'fora_da_janela', sem_resposta: true) unless depois.conversation.can_reply_automatically?

    falar(depois, agent_inbox, adiamentos, tentativa)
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
  def terminar(depois, desfecho, sem_resposta: false)
    chamada = chamar_a_equipe_se_precisa(depois, sem_resposta)
    return Rails.logger.warn("[voz] turno de depois: nota da equipe não entrou call=#{depois.call.id}") if chamada == false

    depois.marcar!(desfecho)
  end

  # true/false (a nota entrou ou não), nil quando não precisa chamar.
  def chamar_a_equipe_se_precisa(depois, sem_resposta)
    return if depois.equipe_chamada?

    partes = motivos_da_equipe(depois, sem_resposta)
    return dona_avisada(depois) if partes.empty? && depois.depende_da_equipe?

    chamar_equipe(depois, partes) if partes.any?
  end

  # [[chave do i18n, valores], ...]. O combinado com dona (C6) já está na nota para ela; a ferramenta sem confirmação,
  # não: essa vem para a equipe mesmo assim.
  def motivos_da_equipe(depois, sem_resposta)
    partes = []
    if depois.depende_da_equipe?
      partes << ['combinado', { combinado: depois.combinado }] unless dona_do_toque?(depois)
    elsif sem_resposta && depois.pendentes.any?
      partes << ['sem_resposta', { agente: depois.agent.name }]
    end
    partes << ['ferramenta_sem_confirmacao', { ferramentas: depois.sem_confirmacao.join(', ') }] if depois.sem_confirmacao.any?
    partes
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

    avisou, anotou = Autonomia::Agents::Voz::AvisoAEquipe.avisar_e_anotar(agent: depois.agent, conversation: conversa,
                                                                          reason: 'human_requested', nota: nota)
    Rails.logger.info("[voz] turno de depois chamou a equipe call=#{depois.call.id} motivo=#{partes.map(&:first).join('+')} " \
                      "avisou=#{avisou} anotou=#{anotou}")
    return false unless anotou

    depois.equipe_chamada!
    true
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
