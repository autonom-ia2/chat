# Quando a agente de IA atende a ligação que começou a tocar (#3530, contrato v1 §7). A agente é a que responde pela
# conversa (Autonomia::Agents::QuemResponde), ligada, com "Atender ligações" e a flag `agente_de_voz` na conta. A regra
# é a da gaveta "Ligações" (config['calls']['answer']): no horário da equipe da caixa (o mesmo do texto,
# Operate::HorarioDaCaixa) e fora dele, cada um "na hora", "depois de N toques" ou "não atende". A caixa sem horário
# usa só a regra do horário. O painel não recebe os toques do WhatsApp: 1 toque = 5 s, contados de agora.
#
# Só agenda: o AgenteAtendeJob confere de novo, na hora, se a ligação ainda toca. Nunca levanta: a ligação toca para a
# equipe como sempre, com ou sem a agente.
class Waha::Ligacoes::Ia::Decisao
  SEGUNDOS_POR_TOQUE = 5

  def initialize(call)
    @call = call
  end

  def agendar
    agente = quem_atende
    return if agente.nil?

    espera = espera(agente.ligacoes['answer'])
    return if espera.nil?

    Waha::Ligacoes::AgenteAtendeJob.set(wait: espera.seconds).perform_later(@call.id, agente.id)
    # O cartão de quem vê a ligação tocar conta os toques que faltam ("Se ninguém atender, Bia atende daqui a 2 toques").
    @call.broadcast_voice_call_event('agente_vai_atender', agente: agente.name, segundos: espera) if pode_prometer?
  rescue StandardError => e
    Rails.logger.error("[voz] decisão de atender falhou call=#{@call.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: @call.account).capture_exception
    nil
  end

  # A agente que atende esta ligação, ou nil. "Deixar com Bia" no cartão usa para atender já, e a ponte confere de novo
  # na hora de atender (#3530). Só a ligação que o cliente fez: a que a equipe fez para o cliente (#3509) também nasce
  # `ringing`, e a agente nunca a assume.
  def quem_atende
    return unless @call.incoming?
    return unless @call.account.feature_enabled?(Autonomia::Agents::LigacoesNaTela::FLAG)

    agente = Autonomia::Agents::QuemResponde.agent_inbox(@call.conversation)&.agent
    agente if atende_ligacoes?(agente)
  end

  # Sem a chave da conta, ou com a OpenAI recusando, o cartão não promete que ela atende (o job ainda tenta), e "Deixar
  # com Bia" responde que ela não pode.
  def pode_prometer?
    Autonomia::Agents::Voz::Sessao.chave(@call.account).present? && Autonomia::Agents::Voz::Parada.motivo(@call.account_id).nil?
  end

  private

  # A agente que atende o cliente e tem as ligações recebidas ligadas.
  def atende_ligacoes?(agente)
    agente&.atende_cliente? && agente.ligacoes&.dig('inbound')
  end

  def espera(resposta)
    regra = aberta? ? resposta['business_hours'] : resposta['outside']
    case regra
    when 'now' then 0
    when 'after_rings' then resposta['rings'].to_i * SEGUNDOS_POR_TOQUE
    end
  end

  # Sem horário da equipe na caixa (nil), vale a regra do horário.
  def aberta?
    Autonomia::Agents::Operate::HorarioDaCaixa.new(conversation: @call.conversation).aberta_agora != false
  end
end
