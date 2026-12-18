# Uma ligação atendida pela agente de IA (#3530, contrato v1 §2, §3 e §9): liga o áudio do motor WAHA ao motor de voz
# (#3656: a OpenAI Realtime, MotorDeVoz::Realtime, ou o GPT-Live, MotorDeVoz::Live, #3659; cada um guarda tudo o que é do
# seu modelo, e a ligação diz qual é o dela, Ligacao#motor_de_voz). Roda como uma tarefa no laço de eventos da ponte
# (Servidor), com uma fibra por sentido do áudio.
#
# 1. Enquanto a ligação ainda toca, abre a sessão e pede a saudação (Saudacao).
# 2. Atende no motor (a reserva do Ia::Atendimento: quem da equipe atendeu antes vence) e abre o áudio.
# 3. Conversa: o áudio do cliente sobe para o motor de voz; a fala da agente desce para o motor (Saida), com
#    interrupção quando o cliente fala por cima. Ferramentas, falas ao vivo e custo: EventosDaVoz; a espera das
#    ferramentas (a fala enquanto rodam, a janela, o teto e o resultado que chega tarde): EsperaDaFerramenta.
# 4. Fim: o cliente desligou (o motor avisa e o StatusJob fecha o registro) ou a agente se despediu depois de conversar.
#    Todo outro fim (a OpenAI ou o motor caiu, o crédito acabou, a voz do cliente não chegou, a ponte parou) fecha como
#    "caiu" e passa pelo fim ruim (#3606, Ia::FimRuim): a equipe fica sabendo o motivo e que precisa chamar o cliente
#    por escrito. O áudio do motor que cai volta com senha nova enquanto o motor disser que a ligação segue,
#    por até 30 s. Enquanto a ligação está em curso, a ponte renova o sinal de vida dela (SinalDeVida): se o processo
#    morrer sem chegar ao fim, a varredura (SemPonte) encerra a ligação.
# 5. O que o cliente escreve no WhatsApp durante a ligação vai para a voz (MensagensNaLigacao, #3606 C4). Depois do fim,
#    o turno de depois (Voz::DepoisDaLigacao) manda por escrito o combinado, o resultado de ferramenta que chegou tarde e
#    responde o que ficou sem resposta.
#
# Tudo que toca o Rails sai do laço para uma thread (`fora_do_laco`): as conexões do ActiveRecord são por thread, e
# duas fibras na mesma thread disputariam a mesma conexão.
class Waha::Ligacoes::Ia::Ponte
  include Waha::Ligacoes::Ia::EventosDaVoz
  include Waha::Ligacoes::Ia::Saudacao
  include Waha::Ligacoes::Ia::MensagensNaLigacao
  include Waha::Ligacoes::Ia::OuvintesNaPonte

  Audio = Waha::Ligacoes::Ia::Audio
  Conexao = Waha::Ligacoes::Ia::Conexao
  VOLTA_DO_MOTOR = 30
  # Como sai o registro quando quem desliga é a agente (o mesmo vocabulário do atendente, Atendimento#desligar).
  DESLIGOU = 'agent_hangup'.freeze
  CAIU = 'agent_disconnected'.freeze
  # A voz do cliente não chegou (#3606 V6): a linha da conversa mostra a ligação como caída (Status::CAIU).
  SEM_SOM = 'media_failed'.freeze
  SinalDeVida = Waha::Ligacoes::Ia::SinalDeVida

  def initialize(pedido)
    @call_id = pedido['call_id']
    @agent_id = pedido['agent_id']
    @saida = Waha::Ligacoes::Ia::Saida.new
    @ultima_atividade = relogio
  end

  def rodar
    @ligacao = fora_do_laco { Waha::Ligacoes::Ia::Ligacao.preparar(@call_id, @agent_id) }
    return if @ligacao.nil?

    saudacao = saudar || saudar_pela_realtime
    return if saudacao.nil? || !fora_do_laco { @ligacao.atender }

    @atendida_em = relogio
    renovar_sinal
    @motor = abrir_motor_ou_marcar
    @saida.acrescentar(saudacao)
    @saudando = true
    conversar
  rescue StandardError => e
    Rails.logger.error("[voz] ponte call=#{@call_id} #{e.class}")
  ensure
    encerrar
  end

  private

  # A OpenAI recusa a chave revogada ou errada já na abertura do WebSocket (HTTP 401), antes de qualquer evento. O Live
  # que não abre por outro motivo (o api_base da conta sem o Live, 404, ou a conexão que cai na abertura) cai para a
  # Realtime.
  # O ApiBaseGuard (dentro do endereço) consulta o DNS (Resolv em Ruby puro): fora do laço, como o resto do Rails.
  def abrir_voz(chave)
    motor_de_voz = @ligacao.motor_de_voz
    motor_de_voz.new(Conexao.abrir(fora_do_laco { motor_de_voz.endereco(chave) }, cabecalhos: motor_de_voz.cabecalhos(chave)))
  rescue Async::WebSocket::ConnectionError => e
    nao_abriu(e.response&.status || 'sem_resposta')
  rescue IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError
    nao_abriu('conexao')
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
    @filhas = %i[tocar ouvir_motor vigiar_silencio ouvir_voz manter_vivo vigiar_mensagens vigiar_espera]
              .map { |parte| em_paralelo(tarefa, parte) }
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
      saudacao_tocou if @saudando && !@saida.tocando?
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
      next para_a_voz { |voz| voz.enviar_audio(dado) } if dado.is_a?(String)
      next repassar_ouvintes(dado) if dado.is_a?(Hash)

      fora_do_laco { @ligacao.audio_caiu }
      volta = voltar_ao_motor
      fora_do_laco { @ligacao.audio_perdido_ate(Time.current.to_f.round(3)) }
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

  def manter_vivo
    loop do
      sleep SinalDeVida::A_CADA
      renovar_sinal
    end
  end

  # O Redis que falha uma vez não derruba a ligação: o sinal vale VALE segundos, a próxima volta tenta de novo, e a
  # varredura só olha a ligação atendida há mais que SemPonte::PRAZO.
  def renovar_sinal
    fora_do_laco { SinalDeVida.renovar(@call_id) }
  rescue StandardError => e
    Rails.logger.warn("[voz] sinal de vida não renovou call=#{@call_id} #{e.class}")
  end

  def terminar(motivo)
    @fim ||= motivo
    @acabou&.signal
  end

  def encerrar
    ultimos_eventos(@voz&.fechar)
    @motor&.fechar
    return unless @atendida_em

    fora_do_laco do
      seguir = desligar_conforme_o_fim
      @ligacao.fechar_na_ponte
      SinalDeVida.apagar(@call_id)
      depois_das_ferramentas(&seguir)
    end
  rescue StandardError => e
    Rails.logger.error("[voz] fim da ponte call=#{@call_id} #{e.class}")
  end

  # O cliente desligou: o motor avisa e o StatusJob fecha o registro. Nos outros casos quem desliga é a agente, e o fim
  # ruim vale mesmo se o registro fechou por outro caminho no mesmo instante (o cliente desligou a agente muda): o
  # FimRuim só age uma vez por ligação. O fim bom pede o turno de depois; o ruim, o FimRuim (#3606 C1/C4). Os dois são
  # devolvidos para depois: a ponte marca o fim no registro (a varredura não toma a espera por queda) e só então espera a
  # ferramenta que ainda roda (#3642 A1, EsperaDaFerramenta#depois_das_ferramentas).
  def desligar_conforme_o_fim
    return -> { @ligacao.depois } if @fim == :cliente
    return @ligacao.desligar(DESLIGOU).then { -> { @ligacao.depois } } if @fim == :despedida && @cliente_falou

    motivo = motivo_ruim
    case motivo
    when :sem_audio then @ligacao.nao_falou(CAIU)
    when :sem_som then @ligacao.desligar(SEM_SOM)
    else @ligacao.desligar(CAIU)
    end
    -> { @ligacao.fim_ruim(motivo) }
  end

  # A despedida sem nada do cliente transcrito desde a saudação é a voz dele que não chegou (#3606 V6). Sem fim marcado,
  # a tarefa parou de fora (o deploy passou da drenagem) ou um erro inesperado subiu: a ponte parou.
  def motivo_ruim
    return :sem_som if @fim == :despedida

    @fim || :ponte_parou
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
