# O que o atendente faz na ligação da caixa WAHA pelo painel (#3502): atender, recusar e desligar. Tudo debaixo da
# trava da linha do `Call`, como o Whatsapp::CallService: dois atendentes no mesmo toque, o segundo recebe
# AlreadyAccepted (409) e o cartão dele diz quem atendeu. O motor é chamado antes de mudar o registro; se ele recusar,
# nada muda aqui e o celular continua tocando.
#
# Limite: uma ligação por atendente (regra do Rodrigo), não por caixa. Atender outra encerra a que estava em curso
# com ele. O motor não tem limite por caixa: duas ligações ao mesmo tempo na mesma caixa, com dois atendentes, valem.
class Waha::Ligacoes::Atendimento
  def initialize(call:, agent:, motor: nil)
    @call = call
    @agent = agent
    @motor = motor || Waha::Ligacoes::Motor.new(call.inbox)
  end

  # Devolve o endereço do áudio (com a senha curta) para o navegador de quem atendeu.
  def atender
    # Sem o segredo do áudio, atender deixaria o cliente numa ligação muda: o motor nem é chamado.
    raise Voice::CallErrors::CallFailed, 'Calls audio is off' unless Waha::Ligacoes::TokenDoAudio.configurado?

    # Confere antes de encerrar a outra: tocar em "Atender" numa ligação que um colega já pegou não derruba a dele.
    @call.reload
    conferir_se_ainda_toca!
    encerrar_a_outra_do_atendente
    @call.with_lock do
      conferir_se_ainda_toca!
      chamar_motor { @motor.aceitar(@call.provider_call_id) }
      @call.update!(status: 'in_progress', accepted_by_agent_id: @agent.id, started_at: Time.current)
      assumir_conversa
      @call.broadcast_voice_call_event('accepted', accepted_by_agent_id: @agent.id, accepted_by_agent_name: @agent.available_name)
    end
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'answered', 'agente' => @agent.available_name)
    endereco_do_audio
  end

  def recusar
    @call.with_lock do
      next if @call.terminal? || @call.in_progress?

      chamar_motor { @motor.recusar(@call.provider_call_id) }
      encerrar!('rejected', end_reason: 'agent_rejected', accepted_by_agent_id: @agent.id)
    end
  end

  def desligar
    @call.with_lock do
      next if @call.terminal?

      chamar_motor { @motor.encerrar(@call.provider_call_id) }
      if @call.in_progress?
        encerrar!('completed', end_reason: 'agent_hangup', duration_seconds: duracao)
      else
        encerrar!('no_answer', end_reason: 'agent_hangup')
      end
    end
    return unless @call.status == 'completed' && @call.accepted_by_agent_id.present?

    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'ended',
                                               'agente' => @call.accepted_by_agent&.available_name,
                                               'duracao' => @call.duration_seconds)
  end

  # Senha nova para voltar ao áudio (a internet caiu ou a página recarregou). Só de quem atendeu, com a ligação em curso.
  def endereco_do_audio
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' unless @call.in_progress?
    raise Voice::CallErrors::AlreadyAccepted, 'Call accepted by another agent' unless @call.accepted_by_agent_id == @agent.id

    @motor.endereco_do_audio(@call.provider_call_id)
  end

  private

  def conferir_se_ainda_toca!
    raise Voice::CallErrors::AlreadyAccepted, 'Call already accepted by another agent' if @call.in_progress?
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' if @call.terminal?
  end

  def chamar_motor
    yield
  rescue Waha::Client::NotFound
    # O motor não tem mais a ligação: o cliente desistiu ou outro aparelho atendeu.
    raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended'
  rescue Waha::Client::Error, Waha::Ligacoes::TokenDoAudio::SemSegredo => e
    Rails.logger.error("[waha calls] motor recusou #{e.class}")
    raise Voice::CallErrors::CallFailed, 'Engine refused the call action'
  end

  def encerrar_a_outra_do_atendente
    Call.waha.where(accepted_by_agent_id: @agent.id, status: 'in_progress').where.not(id: @call.id).find_each do |outra|
      self.class.new(call: outra, agent: @agent, motor: outra.inbox_id == @call.inbox_id ? @motor : nil).desligar
    rescue Voice::CallErrors::CallFailed, Voice::CallErrors::CallAlreadyEnded
      nil
    end
  end

  def assumir_conversa
    conversa = @call.conversation
    atributos = { additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => @call.display_status) }
    atributos[:assignee] = @agent if conversa.assigned_entity.nil?
    conversa.update!(atributos)
  end

  def duracao
    @call.started_at ? (Time.current - @call.started_at).to_i : nil
  end

  def encerrar!(status, **atributos)
    @call.update!(status: status, meta: (@call.meta || {}).merge('ended_at' => Time.zone.now.to_i), **atributos)
    conversa = @call.conversation
    conversa.update!(additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => @call.display_status))
    @call.broadcast_voice_call_event('ended', status: @call.display_status, end_reason: @call.end_reason,
                                              duration_seconds: @call.duration_seconds,
                                              accepted_by_agent_id: @call.accepted_by_agent_id,
                                              accepted_by_agent_name: @call.accepted_by_agent&.available_name)
  end
end
