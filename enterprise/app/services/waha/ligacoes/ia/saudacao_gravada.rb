require 'async'

# A saudação da agente na voz do GPT-Live (#3659). O Live demora para começar a falar e não repete uma frase com as
# mesmas palavras, então a saudação é um clipe: gravado uma vez por agente e por sotaque da ligação (#3662: `sotaque` é a
# seção de Voz::Sotaque da ligação), numa sessão curta do Live (~8 s, na chave da conta), e guardado por VALE. Mudou o
# texto da saudação, a voz, o nome ou o sotaque, a chave muda e outro é gravado.
#
# Roda fora do laço da ponte (a thread de `fora_do_laco`), com um laço próprio só para a gravação. A primeira ligação
# depois de uma mudança espera a gravação enquanto o telefone toca; as seguintes pegam o clipe guardado na hora.
class Waha::Ligacoes::Ia::SaudacaoGravada
  Conexao = Waha::Ligacoes::Ia::Conexao
  Sessao = Autonomia::Agents::Voz::SessaoLive
  VALE = 30.days
  PRAZO = 40
  # A fala termina depois deste silêncio: mais que o da ligação, para a pausa no meio da saudação não cortar o clipe.
  CAUDA_MS = 2_500
  # Do silêncio que fecha a gravação, o que fica no fim do clipe.
  FIM_DO_CLIPE_MS = 200
  SOBRA = (CAUDA_MS - 100 - FIM_DO_CLIPE_MS) * Sessao::TAXA * 2 / 1000
  # Menos que 1 s não é uma saudação (um estalo, uma palavra solta): não é guardado, e a próxima ligação grava de novo.
  MINIMO = Sessao::TAXA * 2

  # Os segundos da sessão que gravou (o uso a cobrar); nil quando o clipe veio guardado.
  attr_reader :segundos

  def initialize(agent:, chave:, texto:, sotaque:)
    @agent = agent
    @chave = chave
    @pedido = Sessao.gravar(agent: agent, instrucoes: Autonomia::Agents::Voz::Instrucao.da_saudacao(agent, sotaque), texto: texto)
  end

  # O clipe, PCM 16 kHz, ou nil se o Live não gravou (a ligação segue tocando para a equipe).
  def audio
    guardado = Redis::Alfred.get(onde)
    return Base64.decode64(guardado) if guardado.present?

    gravado = gravar
    return if gravado.nil? || gravado.bytesize < MINIMO

    Redis::Alfred.setex(onde, Base64.strict_encode64(gravado), VALE)
    gravado
  end

  private

  def onde
    "voz:saudacao:#{@agent.account_id}:#{@agent.id}:#{Digest::SHA256.hexdigest(@pedido.to_json).first(20)}"
  end

  def gravar
    Sync do |tarefa|
      conexao = Conexao.abrir(Sessao.endereco(@chave), cabecalhos: Autonomia::Agents::Voz::Sessao.cabecalhos(@chave))
      conexao.enviar_json(@pedido)
      tarefa.with_timeout(PRAZO) { ouvir(conexao, tarefa) }
    ensure
      conexao&.fechar
    end
  rescue StandardError => e
    Rails.logger.warn("[voz] a saudação não gravou agent=#{@agent.id} #{e.class}")
    nil
  end

  # O clipe quando a fala terminou; nil se o Live recusou ou fechou antes.
  def ouvir(conexao, tarefa)
    fala = Waha::Ligacoes::Ia::MotorDeVoz::FalaContinua.new(cauda_ms: CAUDA_MS)
    clipe = ''.b
    while (evento = conexao.ler)
      case tipo(evento)
      when 'error' then return recusou(evento)
      when 'session.started' then entrada = comecou(conexao, tarefa)
      when 'session.output_audio.delta' then return clipe.byteslice(0, [clipe.bytesize - SOBRA, 0].max) if gravou?(fala, clipe, evento)
      end
    end
    nil
  ensure
    terminou(entrada)
  end

  def tipo(evento)
    evento['type'] if evento.is_a?(Hash)
  end

  # Junta o pedaço ao clipe; verdadeiro quando a fala terminou.
  def gravou?(fala, clipe, evento)
    pcm, marco = fala.passar(Base64.decode64(evento['delta'].to_s))
    clipe << pcm if pcm
    marco == :terminou
  end

  def terminou(entrada)
    entrada&.stop
    @segundos = (relogio - @inicio).round(3) if @inicio
  end

  # A sessão recebe silêncio enquanto grava, como nas provas: a entrada do Live nunca para.
  def comecou(conexao, tarefa)
    @inicio = relogio
    tarefa.async do
      loop do
        conexao.enviar_json(Sessao.audio(Sessao::MUDO))
        sleep 0.1
      end
    rescue Conexao::Fechada, IOError, SystemCallError
      nil
    end
  end

  def recusou(evento)
    Rails.logger.warn("[voz] o Live recusou gravar a saudação agent=#{@agent.id} code=#{evento.dig('error', 'code')}")
    nil
  end

  def relogio
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
