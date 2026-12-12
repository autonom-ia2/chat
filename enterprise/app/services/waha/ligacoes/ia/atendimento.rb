# A agente de IA atende a ligação da caixa WAHA (#3530, contrato v1 §2.1): a mesma reserva do atendente
# (Waha::Ligacoes::Atendimento), para quem tocar "Atender" no mesmo instante receber o 409 com o nome da agente, e o
# mesmo motor. Quem atendeu antes vence: a agente desiste em silêncio e o cartão segue como está. Depois, a ligação fica
# `in_progress` com `meta['agente_ia']` e sem `accepted_by_agent_id` (não é uma pessoa da equipe).
class Waha::Ligacoes::Ia::Atendimento
  RESERVA = Waha::Ligacoes::Atendimento::RESERVA
  MARCA = 'agente_ia'.freeze
  # #3759: o nome da agente fica na ligação ao atender. O cartão e a linha da conversa leem daqui, sem consulta por
  # ligação, e a ligação antiga não perde "Atendida por" quando a agente é apagada ou renomeada.
  NOME = 'agente_ia_nome'.freeze
  EM_CURSO = Waha::Ligacoes::Atendimento::EM_CURSO

  def initialize(call:, agent:, motor: nil)
    @call = call
    @agent = agent
    @motor = motor || Waha::Ligacoes::Motor.da_ligacao(call)
  end

  # true quando atendeu. false quando a ligação já não toca, alguém reservou antes ou o motor recusou.
  def atender
    return false unless reservar

    aceitar_no_motor ? confirmar : false
  end

  def endereco_do_audio
    @motor.endereco_do_audio(@call.provider_call_id)
  end

  # A ligação como o motor a vê agora: `in_progress` enquanto segue (a ponte pode voltar ao áudio).
  # nil quando o motor não respondeu: não dá para saber se o cliente desligou.
  def em_curso_no_motor?
    @motor.ligacao(@call.provider_call_id).to_h['status'] == EM_CURSO
  rescue Waha::Client::Error
    nil
  end

  # A agente desliga (despedida, silêncio do cliente, falha da OpenAI). `motivo` vira o `end_reason`. true quando foi
  # este desligar que fechou o registro (false: já tinha fechado por outro caminho, como o cliente desligando).
  def desligar(motivo)
    encerrou = @call.with_lock do
      next false if @call.terminal?

      begin
        @motor.encerrar(@call.provider_call_id)
      rescue Waha::Client::Error => e
        Rails.logger.warn("[voz] motor não desligou #{e.class}")
      end
      Waha::Ligacoes::Fim.encerrar!(@call, 'completed', end_reason: motivo, duration_seconds: duracao)
      true
    end
    linha_do_fim
    encerrou
  end

  # O áudio não abriu depois de atender: ninguém falou com o cliente. Desliga no motor e fecha como não atendida, com
  # a linha da conversa em "perdida" (o cliente fica com a ligação perdida e a equipe é avisada por quem chamou).
  # true quando foi este que fechou o registro.
  def nao_falou(motivo)
    encerrou = @call.with_lock do
      next false if @call.terminal?

      begin
        @motor.encerrar(@call.provider_call_id)
      rescue Waha::Client::Error => e
        Rails.logger.warn("[voz] motor não desligou #{e.class}")
      end
      Waha::Ligacoes::Fim.encerrar!(@call, 'no_answer', end_reason: motivo)
      true
    end
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'missed', {}) if encerrou
    encerrou
  end

  def self.nome_na_linha(call)
    call.meta.to_h[NOME].presence || Autonomia::Agents::Agent.find_by(id: call.meta.to_h[MARCA])&.name
  end

  private

  def reservar
    @call.with_lock do
      next false unless @call.status == 'ringing'
      next false if @call.meta.to_h.dig(RESERVA, 'ate').to_i > Time.zone.now.to_i

      reserva = { MARCA => @agent.id, 'nome' => @agent.name, 'ate' => Time.zone.now.to_i + Waha::Ligacoes::Atendimento::RESERVA_VALE }
      @call.update!(meta: (@call.meta || {}).merge(RESERVA => reserva))
      true
    end
  end

  # O atender falhou ou ficou sem resposta (Timeout), mas o motor pode ter atendido: como no atendimento pela equipe
  # (Waha::Ligacoes::Atendimento#conferir_no_motor!), pergunta a ele antes de soltar a reserva. A ligação muda vinha
  # daqui: o motor atendia, a resposta chegava depois do prazo, a agente desistia, e ninguém mandava áudio. Agora:
  # - em curso: a agente segue e fala;
  # - sem resposta também: a agente segue (se o motor não tinha atendido, o áudio não abre e a ponte desliga a ligação;
  #   ligação desligada o cliente percebe e chama de novo, ligação muda não);
  # - ainda tocando ou acabou: a reserva volta para a equipe (a que acabou fecha pelo evento do conector).
  # A porta oficial (#3759) sabe quando a Meta não atendeu ninguém (PortaOficial::NaoAtendeu): volta para a equipe já.
  def aceitar_no_motor
    @motor.aceitar(@call.provider_call_id)
    true
  rescue Waha::Client::Error => e
    Rails.logger.warn("[voz] motor recusou atender #{e.class}")
    return true unless e.is_a?(Whatsapp::Ligacoes::PortaOficial::NaoAtendeu) || em_curso_no_motor? == false

    liberar
    false
  end

  def liberar
    @call.with_lock do
      next unless @call.meta.to_h.dig(RESERVA, MARCA) == @agent.id

      @call.update!(meta: @call.meta.except(RESERVA))
    end
  end

  def confirmar
    confirmou = @call.with_lock do
      # Conferir o motor pode passar da reserva: se alguém da equipe reservou ou atendeu nesse meio-tempo, a ligação é dela.
      reserva = @call.meta.to_h[RESERVA]
      next false unless @call.status == 'ringing' && (reserva.nil? || reserva[MARCA] == @agent.id)

      meta = (@call.meta || {}).except(RESERVA).merge(MARCA => @agent.id, NOME => @agent.name, **dona)
      @call.update!(status: EM_CURSO, started_at: Time.current, meta: meta)
      marcar_conversa
      @call.broadcast_voice_call_event('accepted', accepted_by_agent_id: nil, accepted_by_agent_name: @agent.name, agente_ia: true)
      true
    end
    return false unless confirmou

    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'answered', 'agente' => @agent.name, 'agente_ia' => true)
    # #3606 C6: o cliente que já está com uma pessoa da equipe; a nota para ela sai no fim, com ou sem o resumo.
    Waha::Ligacoes::NotaParaADona.agendar(@call)
    true
  end

  # A dona da conversa na hora em que a agente atende (#3606 C6): a nota para ela vai para esta pessoa, mesmo que a
  # conversa passe para outra depois da ligação. Gravada mesmo vazia: sem dona no atendimento, a da promessa não vale.
  def dona
    { Waha::Ligacoes::NotaParaADona::DONA => @call.conversation.assignee_id }
  end

  # A ligação da API oficial (#3759) tem a linha da conversa no registro do Voice, não a do conector WAHA.
  def marcar_conversa
    Voice::CallMessageBuilder.new(@call).update_status!(status: EM_CURSO) if @call.whatsapp?
    conversa = @call.conversation
    conversa.update!(additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => @call.display_status))
  end

  def linha_do_fim
    return unless @call.status == 'completed'

    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'ended',
                                               'agente' => @agent.name, 'agente_ia' => true, 'duracao' => @call.duration_seconds,
                                               'caiu' => Waha::Ligacoes::Status::CAIU.include?(@call.end_reason) || nil)
  end

  def duracao
    @call.started_at ? (Time.current - @call.started_at).to_i : nil
  end
end
