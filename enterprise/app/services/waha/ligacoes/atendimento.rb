# O que o atendente faz na ligação da caixa WAHA pelo painel (#3502): atender, recusar e desligar. Dois atendentes no
# mesmo toque: o primeiro reserva a ligação (sob a trava da linha, por instantes) e o segundo recebe AlreadyAccepted
# (409) com o nome de quem atendeu. O motor é chamado sem a trava, porque atender pode levar até 15 s e o aviso do fim
# que chega nesse meio não pode esperar. Se o motor recusar, a reserva sai e o celular continua tocando.
#
# Nenhuma ligação fica presa: o motor que não conhece mais a ligação (404) fecha o registro aqui também; o atender
# que fica sem resposta pergunta ao motor como a ligação está antes de dizer qualquer coisa à pessoa.
#
# Limite: uma ligação por atendente (regra do Rodrigo), não por caixa. Atender outra encerra a que estava em curso
# com ele. O motor não tem limite por caixa: duas ligações ao mesmo tempo na mesma caixa, com dois atendentes, valem.
#
# Ligação feita pelo atendente (#3509): não se atende (quem atende é o cliente); recusar é o mesmo que desligar, sem
# trocar quem ligou. Desligar enquanto chama cancela (`cancelled_here`, ou `ringing_timeout` quando o cartão desistiu de
# esperar), e a linha da conversa recebe o fim pela LinhaDeSaida. Atender uma recebida desliga também a ligação que o
# atendente estava fazendo, ainda chamando.
class Waha::Ligacoes::Atendimento
  # Em `meta`: quem está atendendo enquanto o motor não responde.
  RESERVA = 'atendendo'.freeze
  # A reserva vale o tempo de o motor responder, com folga; vencida, outro atendente pode tentar.
  RESERVA_VALE = Waha::Client::Ligacoes::ACCEPT_TIMEOUT + 10
  EM_CURSO = 'in_progress'.freeze

  # O motor não respondeu a tempo e a consulta ao estado dele também falhou: não dá para saber se atendeu.
  EstadoIncerto = Class.new(Voice::CallErrors::CallFailed)

  def initialize(call:, agent:, motor: nil)
    @call = call
    @agent = agent
    @motor = motor || Waha::Ligacoes::Motor.new(call.inbox)
  end

  # Devolve o endereço do áudio (com a senha curta) para o navegador de quem atendeu.
  def atender
    raise Voice::CallErrors::NotRinging, 'Outgoing call is answered by the customer' if @call.outgoing?

    conferir_se_pode_atender!
    reservar!
    aceitar_no_motor
    confirmar!
    # Só depois que o motor atendeu esta: se ela já tinha acabado ou um colega pegou, a ligação em curso não cai.
    encerrar_a_outra_do_atendente
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'answered', 'agente' => @agent.available_name)
    endereco_do_audio
  end

  def recusar
    return desligar if @call.outgoing?

    @call.with_lock do
      next if @call.terminal? || @call.in_progress?
      next Waha::Ligacoes::Fim.sumiu!(@call) if chamar_motor { @motor.recusar(@call.provider_call_id) } == :sumiu

      Waha::Ligacoes::Fim.encerrar!(@call, 'rejected', end_reason: 'agent_rejected', accepted_by_agent_id: @agent.id)
    end
  end

  def desligar(sem_resposta: false)
    @call.with_lock do
      next if @call.terminal?

      if chamar_motor { @motor.encerrar(@call.provider_call_id) } == :sumiu
        Waha::Ligacoes::Fim.sumiu!(@call)
      elsif @call.in_progress?
        Waha::Ligacoes::Fim.encerrar!(@call, 'completed', end_reason: 'agent_hangup', duration_seconds: duracao)
      else
        Waha::Ligacoes::Fim.encerrar!(@call, 'no_answer', end_reason: motivo_de_desligar_sem_conversa(sem_resposta))
      end
    end
    contar_na_linha
  end

  # Senha nova para voltar ao áudio (a internet caiu ou a página recarregou). Só de quem atendeu, com a ligação em curso.
  def endereco_do_audio
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' unless @call.in_progress?
    raise Voice::CallErrors::AlreadyAccepted, 'Call accepted by another agent' unless @call.accepted_by_agent_id == @agent.id

    @motor.endereco_do_audio(@call.provider_call_id)
  end

  private

  def conferir_se_pode_atender!
    # Sem o segredo do áudio, atender deixaria o cliente numa ligação muda: o motor nem é chamado.
    raise Voice::CallErrors::CallFailed, 'Calls audio is off' unless Waha::Ligacoes::TokenDoAudio.configurado?
    raise Voice::CallErrors::CallFailed, 'Calls are off for this inbox' unless Waha::Ligacoes::Caixa.ligada?(@call.inbox)
  end

  def reservar!
    @call.with_lock do
      conferir_se_ainda_toca!
      raise Voice::CallErrors::AlreadyAccepted, 'Call being accepted by another agent' if reservada?

      reserva = { 'agente_id' => @agent.id, 'nome' => @agent.available_name, 'ate' => Time.zone.now.to_i + RESERVA_VALE }
      @call.update!(meta: (@call.meta || {}).merge(RESERVA => reserva))
    end
  end

  def reservada?
    @call.meta.to_h.dig(RESERVA, 'ate').to_i > Time.zone.now.to_i
  end

  def conferir_se_ainda_toca!
    raise Voice::CallErrors::AlreadyAccepted, 'Call already accepted by another agent' if @call.in_progress?
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' if @call.terminal?
  end

  def aceitar_no_motor
    @motor.aceitar(@call.provider_call_id)
  rescue Waha::Client::NotFound
    sumiu_ao_atender!
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha calls] atender no motor: #{e.class}")
    conferir_no_motor!(e)
  end

  # O atender falhou ou ficou sem resposta, mas o motor pode ter atendido (inclusive num "Tentar de novo" depois de um
  # atender que não respondeu). Pergunta a ele: em curso, segue para o áudio; acabou, fecha aqui também; ainda tocando,
  # não atendeu. Sem resposta à pergunta depois de um atender sem resposta, diz à pessoa que não dá para saber.
  def conferir_no_motor!(erro)
    estado = @motor.ligacao(@call.provider_call_id)
    return if estado.to_h['status'] == EM_CURSO
    return sumiu_ao_atender!(estado) if estado.nil? || Waha::Ligacoes::Fim.terminou_no_motor?(estado)

    nao_atendeu!
  rescue Waha::Client::Error
    nao_atendeu!(incerto: erro.is_a?(Waha::Client::Timeout))
  end

  def nao_atendeu!(incerto: false)
    liberar!
    raise EstadoIncerto, 'Engine state unknown after the accept timed out' if incerto

    raise Voice::CallErrors::CallFailed, 'Engine refused the call action'
  end

  def sumiu_ao_atender!(estado = nil)
    @call.with_lock { Waha::Ligacoes::Fim.sumiu!(@call, estado) unless @call.terminal? }
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended'
  end

  def liberar!
    @call.with_lock do
      next unless @call.meta.to_h.dig(RESERVA, 'agente_id') == @agent.id

      @call.update!(meta: @call.meta.except(RESERVA))
    end
  end

  def confirmar!
    @call.with_lock do
      # O fim chegou enquanto o motor atendia: o aviso do fim já fechou o registro e o cartão.
      raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' if @call.terminal?

      @call.update!(status: EM_CURSO, accepted_by_agent_id: @agent.id, started_at: Time.current, meta: (@call.meta || {}).except(RESERVA))
      assumir_conversa
      @call.broadcast_voice_call_event('accepted', accepted_by_agent_id: @agent.id, accepted_by_agent_name: @agent.available_name)
    end
  end

  # O motor não conhece mais a ligação (404): :sumiu, e quem chamou fecha o registro.
  def chamar_motor
    yield
  rescue Waha::Client::NotFound
    :sumiu
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha calls] motor recusou #{e.class}")
    raise Voice::CallErrors::CallFailed, 'Engine refused the call action'
  end

  def contar_na_linha
    return Waha::Ligacoes::LinhaDeSaida.terminou!(@call) if @call.outgoing? && @call.terminal?
    return unless @call.status == 'completed' && @call.accepted_by_agent_id.present?

    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'ended',
                                               'agente' => @call.accepted_by_agent&.available_name,
                                               'duracao' => @call.duration_seconds)
  end

  def motivo_de_desligar_sem_conversa(sem_resposta)
    return 'agent_hangup' unless @call.outgoing?

    sem_resposta ? 'ringing_timeout' : 'cancelled_here'
  end

  # A em curso, e a que ele estava fazendo e ainda chama (#3509): o cliente dela não pode atender para o silêncio.
  def encerrar_a_outra_do_atendente
    dele = Call.waha.where(accepted_by_agent_id: @agent.id).where.not(id: @call.id)
    dele.where(status: EM_CURSO).or(dele.outgoing.where(status: 'ringing')).find_each do |outra|
      self.class.new(call: outra, agent: @agent, motor: outra.inbox_id == @call.inbox_id ? @motor : nil).desligar
    rescue Voice::CallErrors::CallFailed, Voice::CallErrors::CallAlreadyEnded
      nil
    end
  end
  # Também quem recebe a passagem de um colega (#3512, Waha::Ligacoes::Passagem#aceitar).
  public :encerrar_a_outra_do_atendente

  def assumir_conversa
    conversa = @call.conversation
    atributos = { additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => @call.display_status) }
    atributos[:assignee] = @agent if conversa.assigned_entity.nil?
    conversa.update!(atributos)
  end

  def duracao
    @call.started_at ? (Time.current - @call.started_at).to_i : nil
  end
end
