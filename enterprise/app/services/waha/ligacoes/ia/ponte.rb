# Uma ligação atendida pela agente de IA (#3530, contrato v1 §2, §3 e §9): liga o áudio do motor WAHA à OpenAI
# Realtime. Roda como uma tarefa no laço de eventos da ponte (Servidor), com uma fibra por sentido do áudio.
#
# 1. Enquanto a ligação ainda toca, abre a sessão e pede a saudação. Chave inválida ou sem crédito aparece aqui, antes
#    de atender, e a ligação segue tocando para a equipe.
# 2. Atende no motor (a reserva do Ia::Atendimento: quem da equipe atendeu antes vence) e abre o áudio.
# 3. Conversa: o áudio do cliente sobe para a OpenAI (16 → 24 kHz); a fala da agente desce para o motor (Saida), com
#    interrupção quando o cliente fala por cima. Ferramentas, falas ao vivo e custo: EventosDaRealtime.
# 4. Fim: o cliente desligou (o motor avisa e o StatusJob fecha o registro), a agente se despediu, o cliente ficou em
#    silêncio, ou a OpenAI caiu (a ligação fecha como "caiu" e a equipe é avisada). O áudio do motor que cai volta com
#    senha nova enquanto o motor disser que a ligação segue, por até 30 s.
#
# Tudo que toca o Rails sai do laço para uma thread (`fora_do_laco`): as conexões do ActiveRecord são por thread, e
# duas fibras na mesma thread disputariam a mesma conexão.
class Waha::Ligacoes::Ia::Ponte
  include Waha::Ligacoes::Ia::EventosDaRealtime

  Audio = Waha::Ligacoes::Ia::Audio
  Conexao = Waha::Ligacoes::Ia::Conexao
  Sessao = Autonomia::Agents::Voz::Sessao
  PRAZO_DA_SAUDACAO = 15
  VOLTA_DO_MOTOR = 30
  # Como sai o registro quando quem desliga é a agente (o mesmo vocabulário do atendente, Atendimento#desligar).
  DESLIGOU = 'agent_hangup'.freeze
  CAIU = 'agent_disconnected'.freeze

  def initialize(pedido)
    @call_id = pedido['call_id']
    @agent_id = pedido['agent_id']
    @saida = Waha::Ligacoes::Ia::Saida.new
    @chamadas = []
    @ultima_atividade = relogio
  end

  def rodar
    @ligacao = fora_do_laco { Waha::Ligacoes::Ia::Ligacao.preparar(@call_id, @agent_id) }
    return if @ligacao.nil?

    abrir_sessao
    saudacao = gerar_saudacao
    return if saudacao.nil? || !fora_do_laco { @ligacao.atender }

    @atendida_em = relogio
    @motor = abrir_motor_ou_marcar
    @saida.acrescentar_pcm(saudacao)
    conversar
  rescue StandardError => e
    Rails.logger.error("[voz] ponte call=#{@call_id} #{e.class}")
  ensure
    encerrar
  end

  private

  def abrir_sessao
    chave = @ligacao.chave
    @openai = abrir_openai(chave)
    @openai.enviar_json(fora_do_laco { @ligacao.sessao })
    @openai.enviar_json(Sessao.falar(fora_do_laco { @ligacao.saudacao }))
  end

  # O áudio da saudação, já em 16 kHz, ou nil se a OpenAI recusou (chave, crédito) ou não respondeu a tempo.
  def gerar_saudacao
    audio = ''.b
    Async::Task.current.with_timeout(PRAZO_DA_SAUDACAO) do
      while (evento = @openai.ler)
        fim = passo_da_saudacao(evento, audio) if evento.is_a?(Hash)
        return fim[:audio] if fim
      end
    end
    nil
  rescue Async::TimeoutError
    Rails.logger.warn("[voz] saudação não chegou a tempo call=#{@call_id}")
    nil
  end

  # { audio: } quando a saudação terminou (audio nil se a OpenAI recusou); nil enquanto ela chega.
  def passo_da_saudacao(evento, audio)
    case evento['type']
    when 'error' then { audio: recusou_a_saudacao(evento) }
    when 'response.done' then { audio: saudacao_pronta(audio, evento['response']) }
    when 'response.output_audio.delta'
      audio << Base64.decode64(evento['delta'].to_s)
      nil
    when 'response.output_audio_transcript.done'
      @fala_da_saudacao = evento['transcript']
      nil
    end
  end

  def saudacao_pronta(audio, resposta)
    custo(Sessao.modelo, resposta.to_h['usage'])
    return recusou_a_saudacao(resposta.to_h['status_details'].to_h) if resposta.to_h['status'] == 'failed'
    return if resposta.to_h['status'] != 'completed'

    fora_do_laco { @ligacao.saudacao_deu_certo }
    Audio.descer(audio.byteslice(0, audio.bytesize - (audio.bytesize % Audio::BLOCO_DA_DESCIDA)))
  end

  # `evento`: o evento `error` da Realtime, ou o `status_details` do response.done que falhou; os dois trazem `error`.
  def recusou_a_saudacao(evento)
    Rails.logger.warn("[voz] OpenAI recusou a saudação call=#{@call_id} code=#{evento.dig('error', 'code')}")
    motivo = Autonomia::Agents::Voz::Parada.motivo_do_erro(evento['error'])
    fora_do_laco { @ligacao.nao_pode_atender(motivo) } if motivo
    nil
  end

  # A OpenAI recusa a chave revogada ou errada já na abertura do WebSocket (HTTP 401), antes de qualquer evento.
  # O ApiBaseGuard (dentro de Sessao.endereco) consulta o DNS (Resolv em Ruby puro): fora do laço, como o resto do Rails.
  def abrir_openai(chave)
    Conexao.abrir(fora_do_laco { Sessao.endereco(chave) }, cabecalhos: Sessao.cabecalhos(chave))
  rescue Async::WebSocket::ConnectionError => e
    fora_do_laco { @ligacao.nao_pode_atender(Autonomia::Agents::Voz::Parada::CHAVE_INVALIDA) } if e.response&.status == 401
    raise
  end

  def abrir_motor
    Conexao.abrir(fora_do_laco { @ligacao.endereco_do_audio })
  end

  # O áudio do motor não abriu depois de atender (o motor não tinha atendido de fato, ou caiu): ninguém falou com o
  # cliente. O fim marca a ligação como não atendida, e não como "atendida pela agente e caiu".
  def abrir_motor_ou_marcar
    abrir_motor
  rescue StandardError
    @fim = :sem_audio
    raise
  end

  # Cada parte numa tarefa; a primeira que chega a um fim (terminar) acorda esta, que para as outras. Parar a tarefa é
  # o que solta a leitura presa num WebSocket: fechar a conexão por outra fibra não a acorda.
  def conversar
    fala('agente', @fala_da_saudacao)
    @acabou = Async::Notification.new
    tarefa = Async::Task.current
    @filhas = %i[tocar ouvir_motor vigiar_silencio ouvir_openai].map { |parte| em_paralelo(tarefa, parte) }
    @acabou.wait unless @fim
  ensure
    Array(@filhas).each(&:stop)
  end

  def em_paralelo(tarefa, parte)
    tarefa.async do
      send(parte)
    rescue StandardError => e
      Rails.logger.error("[voz] #{parte} call=#{@call_id} #{e.class}")
      terminar(:ia_caiu)
    end
  end

  # Um quadro de 60 ms por vez, no ritmo do relógio. Depois da despedida, desliga quando a fala acabou de tocar.
  def tocar
    proximo = relogio
    loop do
      @ultima_atividade = relogio if @saida.tocando?
      enviar_ao_motor(@saida.quadro)
      return terminar(:despedida) if @encerrar && !@saida.tocando?

      proximo += Audio::QUADRO_MS / 1000.0
      espera = proximo - relogio
      sleep(espera) if espera.positive?
    end
  end

  # Enquanto o áudio do motor volta (voltar_ao_motor), o quadro se perde: o cliente ouve um instante de silêncio.
  def enviar_ao_motor(quadro)
    @motor&.enviar_audio(quadro)
  rescue Conexao::Fechada, IOError, Errno::ECONNRESET, Errno::EPIPE
    nil
  end

  def ouvir_motor
    loop do
      dado = ler_do_motor
      next enviar_ia(type: 'input_audio_buffer.append', audio: Base64.strict_encode64(Audio.subir(dado))) if dado.is_a?(String)
      next if dado.is_a?(Hash)

      volta = voltar_ao_motor
      # Só o motor dizendo que a ligação acabou é "o cliente desligou". Sem resposta dele, a agente desliga e avisa a
      # equipe: senão o registro ficaria "em andamento" esperando um aviso que pode não vir.
      return terminar(volta == :encerrada ? :cliente : :motor_sumiu) unless volta == true
    end
  end

  def ler_do_motor
    @motor.ler
  rescue Conexao::Fechada, IOError, Errno::ECONNRESET
    nil
  end

  # O áudio do motor caiu: volta com senha nova enquanto o motor disser que a ligação segue (até 30 s). true quando
  # voltou, :encerrada quando o motor diz que ela acabou, false quando o prazo passou sem resposta.
  def voltar_ao_motor
    limite = relogio + VOLTA_DO_MOTOR
    @motor&.fechar
    @motor = nil
    while relogio < limite
      em_curso = fora_do_laco { @ligacao.em_curso_no_motor? }
      return :encerrada if em_curso == false

      @motor = tentar_abrir_motor if em_curso
      return true if @motor

      sleep 1
    end
    false
  end

  def tentar_abrir_motor
    abrir_motor
  rescue StandardError
    nil
  end

  def terminar(motivo)
    @fim ||= motivo
    @acabou&.signal
  end

  def encerrar
    @openai&.fechar
    @motor&.fechar
    return unless @atendida_em

    fora_do_laco do
      desligar_conforme_o_fim
      @ligacao.gravar_custo
    end
  rescue StandardError => e
    Rails.logger.error("[voz] fim da ponte call=#{@call_id} #{e.class}")
  end

  # O cliente desligou: o motor avisa e o StatusJob fecha o registro. Nos outros casos quem desliga é a agente.
  def desligar_conforme_o_fim
    return if @fim == :cliente
    return @ligacao.desligar(DESLIGOU) if @fim == :despedida

    @fim == :sem_audio ? @ligacao.nao_falou(CAIU) : @ligacao.desligar(CAIU)
    @ligacao.avisar_equipe
  end

  def fora_do_laco(&)
    Thread.new do
      Thread.current.report_on_exception = false
      Rails.application.executor.wrap(&)
    end.value
  end

  def relogio
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def segundos_de_ligacao
    @atendida_em ? (relogio - @atendida_em).round : 0
  end
end
