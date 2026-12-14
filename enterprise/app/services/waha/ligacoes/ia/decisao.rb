# Quando a agente de IA atende a ligação que começou a tocar (#3530, contrato v1 §7). A agente é a que responde pela
# conversa (Autonomia::Agents::QuemResponde), ligada, com "Atender ligações" e a flag `agente_de_voz` na conta. A regra
# é a da gaveta "Ligações" (config['calls']['answer']): no horário da equipe da caixa (o mesmo do texto,
# Operate::HorarioDaCaixa) e fora dele, cada um "na hora", "depois de N toques" ou "não atende". A caixa sem horário
# usa só a regra do horário. O painel não recebe os toques do WhatsApp: 1 toque = 5 s, contados de agora.
#
# Só agenda: o AgenteAtendeJob confere de novo, na hora, se a ligação ainda toca. Nunca levanta: a ligação toca para a
# equipe como sempre, com ou sem a agente. A ordem importa: primeiro decide e guarda a promessa, depois toca
# (`antes_de_atender`), e só então o atendimento entra na fila. Assim o toque já leva quem atende e quando, e a agente
# nunca atende uma ligação que o painel ainda não viu tocar.
class Waha::Ligacoes::Ia::Decisao
  SEGUNDOS_POR_TOQUE = 5
  # A promessa do cartão ("Bia atende daqui a N toques") guardada na ligação: vai junto no toque e em quem abre a página
  # com a ligação já tocando (Waha::Ligacoes::Dados). Sem ela, esse cartão mostraria "Recusar" e derrubaria o cliente.
  PROMESSA = 'agente_vai_atender'.freeze
  # E1 (#3606): "Vou atender no celular" segura a agente este tempo a partir do toque, para a pessoa pegar o celular.
  # Vários toques não a empurram para sempre: no máximo SEGURA_ATE depois do primeiro.
  SEGURA = 'agente_segura'.freeze
  SEGURA_POR = 20
  SEGURA_ATE = 60

  def initialize(call)
    @call = call
  end

  # Se o toque falhar, o atendimento da agente entra na fila do mesmo jeito (e o erro do toque segue): a promessa já
  # gravada não fica sem ninguém para cumpri-la.
  def agendar(antes_de_atender: nil)
    agente, espera = combinar
    begin
      antes_de_atender&.call
    ensure
      atender(agente, espera) if agente
    end
  end

  # A agente que atende esta ligação, ou nil. "Deixar com Bia" no cartão usa para atender já, e a ponte confere de novo
  # na hora de atender (#3530). Só a ligação que o cliente fez: a que a equipe fez para o cliente (#3509) também nasce
  # `ringing`, e a agente nunca a assume. Quem fala é decidido como no texto (Operate.authorized_agent_inbox): o
  # interruptor de Agentes da conta, a lista de números de teste do piloto, a pausa do contratado e o grupo do WhatsApp
  # valem também na voz. A Lia não atende, e o contratado só com a instrução inteira (#3642,
  # LigacoesDoAgente#atende_ligacao?). Fora disso, a ligação toca só para a equipe.
  def quem_atende
    return unless @call.incoming? && canal_atende?

    agente = Autonomia::Agents::Operate.authorized_agent_inbox(@call.conversation)&.agent
    agente if agente&.atende_ligacao?
  end

  # Sem a chave da conta, ou com a OpenAI recusando, o cartão não promete que ela atende (o job ainda tenta), e "Deixar
  # com Bia" responde que ela não pode.
  def pode_prometer?
    Autonomia::Agents::Voz::Sessao.chave(@call.account).present? && Autonomia::Agents::Voz::Parada.motivo(@call.account_id).nil?
  end

  # "Vou atender no celular" (E1): a agente só atende depois de SEGURA_POR segundos a partir de agora, até SEGURA_ATE depois
  # do primeiro toque, e nunca antes do que a caixa já tinha marcado. Vale também sem promessa (a agente sem chave ainda
  # tenta): o AgenteAtendeJob confere a marca.
  # Devolve a hora (epoch, s) em que a agente atende, ou nil se a ligação já parou de tocar.
  def segurar!
    ate = @call.with_lock do
      meta = @call.meta.to_h
      # Já tocando, e a agente ainda não foi chamada: depois disso, segurar não desfaz o atendimento dela.
      next unless @call.status == 'ringing' && meta[Waha::Ligacoes::AgenteAtendeJob::PEDIDA].blank?

      agora = Time.zone.now.to_i
      desde = meta.dig(SEGURA, 'desde') || agora
      hora = nova_hora(meta, agora, desde)
      novo = meta.merge(SEGURA => { 'ate' => hora, 'desde' => desde })
      novo[PROMESSA] = meta[PROMESSA].merge('ate' => hora) if meta[PROMESSA]
      @call.update!(meta: novo)
      hora
    end
    avisar_a_nova_hora if ate
    ate
  end

  private

  # #3759: na caixa da API oficial, só com a porta oficial (configurada, flag da conta e ligações ligadas na caixa).
  def canal_atende?
    return false unless @call.account.feature_enabled?(Autonomia::Agents::LigacoesNaTela::FLAG)

    !@call.whatsapp? || Whatsapp::Ligacoes::PortaOficial.atende?(@call)
  end

  # SEGURA_POR a partir de agora, até SEGURA_ATE depois do primeiro toque, e nunca antes da hora já marcada.
  def nova_hora(meta, agora, desde)
    [[agora + SEGURA_POR, desde + SEGURA_ATE].min, meta.dig(SEGURA, 'ate').to_i, meta.dig(PROMESSA, 'ate').to_i].max
  end

  def avisar_a_nova_hora
    promessa = @call.meta.to_h[PROMESSA]
    return if promessa.blank?

    @call.broadcast_voice_call_event('agente_vai_atender', agente: promessa['nome'], segundos: promessa['ate'] - Time.zone.now.to_i,
                                                           **{ dona: promessa['dona'] }.compact)
  end

  # Quem atende e em quantos segundos, com a promessa guardada na ligação (se der para prometer); nil se ninguém.
  def combinar
    agente = quem_atende
    espera = agente && espera(agente.ligacoes['answer'])
    return if espera.nil?

    prometer(agente, espera) if pode_prometer?
    [agente, espera]
  rescue StandardError => e
    registrar(e)
  end

  def atender(agente, espera)
    Waha::Ligacoes::AgenteAtendeJob.set(wait: espera.seconds).perform_later(@call.id, agente.id)
    return if @call.meta.to_h[PROMESSA].blank?

    # O cartão de quem vê a ligação tocar conta os toques que faltam ("Se ninguém atender, Bia atende daqui a 2 toques").
    @call.broadcast_voice_call_event('agente_vai_atender', agente: agente.name, segundos: espera, **{ dona: dona&.available_name }.compact)
  rescue StandardError => e
    registrar(e)
  end

  # Só enquanto toca: a ligação atendida ou encerrada no meio do caminho não ganha promessa.
  def prometer(agente, espera)
    @call.with_lock do
      next unless @call.status == 'ringing'

      promessa = { 'nome' => agente.name, 'ate' => Time.zone.now.to_i + espera, 'dona' => dona&.available_name, 'dona_id' => dona&.id }.compact
      @call.update!(meta: (@call.meta || {}).merge(PROMESSA => promessa))
    end
  end

  def registrar(erro)
    Rails.logger.error("[voz] decisão de atender falhou call=#{@call.id} #{erro.class}")
    ChatwootExceptionTracker.new(erro, account: @call.account).capture_exception
    nil
  end

  # A Meta derruba a ligação que toca demais sem atender (#3759): na API oficial, a agente atende até o teto.
  def espera(resposta)
    regra = aberta? ? resposta['business_hours'] : resposta['outside']
    segundos = case regra
               when 'now' then 0
               when 'after_rings' then resposta['rings'].to_i * SEGUNDOS_POR_TOQUE
               end
    segundos && @call.whatsapp? ? [segundos, Whatsapp::Ligacoes::PortaOficial::TETO_DO_TOQUE].min : segundos
  end

  # C6 (#3606): a pessoa dona da conversa. A ligação toca para ela antes (Waha::Ligacoes::Toque); a agente segue a regra
  # da caixa, e o cartão diz de quem é o cliente.
  def dona
    @call.conversation.assignee
  end

  # Sem horário da equipe na caixa (nil), vale a regra do horário.
  def aberta?
    Autonomia::Agents::Operate::HorarioDaCaixa.new(conversation: @call.conversation).aberta_agora != false
  end
end
