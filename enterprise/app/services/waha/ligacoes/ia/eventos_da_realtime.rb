# O que a Ponte faz com cada evento da OpenAI Realtime durante a ligação (#3530, contrato v1 §2.5, §4, §5, §9 e §10):
# a fala da agente vai para a Saida, a fala do cliente por cima corta a resposta, as ferramentas rodam no Rails, as
# falas transcritas vão para o cartão "ao vivo" e o uso de cada resposta vira custo. Também vigia o silêncio do cliente.
module Waha::Ligacoes::Ia::EventosDaRealtime
  PRAZO_DA_FERRAMENTA = 20
  EVENTOS = {
    'response.output_audio.delta' => :falou,
    'response.output_audio_transcript.done' => :falou_tudo,
    'conversation.item.input_audio_transcription.completed' => :ouviu,
    'input_audio_buffer.speech_started' => :comecou_a_falar,
    'input_audio_buffer.speech_stopped' => :parou_de_falar,
    'response.function_call_arguments.done' => :pediu_ferramenta,
    'response.done' => :respondeu,
    'error' => :errou
  }.freeze
  SILENCIO = 10
  # A despedida pedida e nunca terminada (a OpenAI não respondeu): passado este prazo, a ligação encerra mesmo assim.
  PRAZO_DA_DESPEDIDA = 20
  PERGUNTA_DO_SILENCIO = 'O cliente ficou em silêncio. Pergunte, com gentileza e em uma frase, se ele ainda está na ligação.'.freeze
  DESPEDIDA_DO_SILENCIO = 'O cliente continua em silêncio. Diga que vai encerrar a ligação, que ele pode chamar de novo ' \
                          'quando quiser, e se despeça em uma frase.'.freeze
  DEMOROU = { erro: 'O sistema não respondeu a tempo e o pedido pode ter sido feito. Não chame esta ferramenta de novo: ' \
                    'diga ao cliente que a equipe vai confirmar.' }.to_json.freeze
  # A agente pediu para desligar sem ter falado nada: a despedida vem antes (a prova de 09/12 desligou calada).
  DESPEDIDA = 'Agradeça ao cliente pelo nome e se despeça em uma frase. Não chame nenhuma ferramenta.'.freeze

  private

  # A OpenAI fechou: se nada mais tinha acabado a ligação, ela caiu.
  def ouvir_openai
    while (evento = @openai.ler)
      tratar(evento) if evento.is_a?(Hash)
    end
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, Errno::ECONNRESET
    nil
  ensure
    terminar(:ia_caiu)
  end

  def enviar_ia(mensagem)
    @openai.enviar_json(mensagem)
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, Errno::ECONNRESET, Errno::EPIPE
    terminar(:ia_caiu)
  end

  def tratar(evento)
    metodo = EVENTOS[evento['type']]
    send(metodo, evento) if metodo
  end

  def falou(evento)
    @falou_na_resposta = true
    @saida.acrescentar(evento['delta'], evento['item_id'])
  end

  def falou_tudo(evento)
    fala('agente', evento['transcript'])
  end

  def comecou_a_falar(_evento)
    @cliente_falando = true
    cliente_falou(interrompe: true)
  end

  def parou_de_falar(_evento)
    @cliente_falando = false
    cliente_falou(interrompe: false)
  end

  def pediu_ferramenta(evento)
    @chamadas << evento
  end

  def respondeu(evento)
    resposta_pronta(evento['response'].to_h)
  end

  # O crédito da chave acabou no meio da ligação (#3606 V1/P3): a agente ficaria muda até o cliente desistir. Termina
  # como "sem crédito", e o fim ruim leva o cliente para o WhatsApp e avisa a equipe. Os outros erros (um truncate fora
  # de hora, por exemplo) não param a conversa.
  def errou(evento)
    Rails.logger.warn("[voz] OpenAI call=#{@call_id} code=#{evento.dig('error', 'code')}")
    terminar(:sem_credito) if sem_credito?(evento['error'])
  end

  def sem_credito?(erro)
    [erro.to_h['code'], erro.to_h['type']].compact.map(&:to_s).intersect?(Crm::Ai::ResponsesClient::Error::SEM_CREDITO)
  end

  # Só fala transcrita conta como "o cliente falou": ruído que a detecção de voz pegou vem vazio.
  def ouviu(evento)
    @cliente_falou = true if evento['transcript'].present?
    fala('cliente', evento['transcript'])
    custo(Autonomia::Agents::Voz::Sessao::TRANSCRICAO, evento['usage'])
  end

  # O cliente falou por cima: a fila da agente esvazia e a OpenAI corta a resposta no ponto que o cliente ouviu. Se ela
  # estava se despedindo, a conversa continua: a despedida cortada não desliga.
  def cliente_falou(interrompe:)
    @ultima_atividade = relogio
    @perguntou_do_silencio = false
    @despedir = false
    @encerrar = false
    cortada = interrompe && @saida.interromper
    return unless cortada

    enviar_ia(type: 'conversation.item.truncate', item_id: cortada[0], content_index: 0, audio_end_ms: cortada[1])
  end

  def resposta_pronta(resposta)
    custo(Autonomia::Agents::Voz::Sessao.modelo, resposta['usage'])
    return terminar(:sem_credito) if resposta['status'] == 'failed' && sem_credito?(resposta.dig('status_details', 'error'))

    falou = @falou_na_resposta
    @falou_na_resposta = false
    # Só a resposta da despedida (marcada em Sessao.orientar) encerra: completa ou recusada no meio (failed,
    # incomplete). Outra resposta que termina depois (a pergunta do silêncio atrasada) não. Cortada pelo cliente não
    # chega aqui com @despedir (cliente_falou já o desligou).
    @encerrar = true if @despedir && resposta.dig('metadata', 'despedida') == 'sim'
    chamadas = @chamadas
    @chamadas = []
    responder(chamadas, falou) if chamadas.any?
  end

  # Cada ferramenta roda no Rails, com prazo; a OpenAI recebe as saídas e segue falando. Quando a agente encerra, a
  # ligação desliga depois que a despedida tocar; se ela ainda não se despediu nesta resposta, despede-se antes.
  def responder(chamadas, falou)
    encerra = chamadas.map { |chamada| devolver(chamada) }.include?(:encerrar)
    return enviar_ia(type: 'response.create') unless encerra
    return @encerrar = true if falou

    despedir!
    enviar_ia(Autonomia::Agents::Voz::Sessao.orientar(DESPEDIDA, despedida: true))
  end

  def devolver(chamada)
    saida, acao = executar(chamada)
    enviar_ia(type: 'conversation.item.create', item: { type: 'function_call_output', call_id: chamada['call_id'], output: saida.to_s })
    acao
  end

  # Passado o prazo, a ferramenta pode seguir rodando no Rails (a thread não é interrompida) e ter feito o que devia: a
  # agente não pode repetir. Enquanto ela roda, o silêncio não conta.
  def executar(chamada)
    @ferramenta_rodando = true
    Async::Task.current.with_timeout(PRAZO_DA_FERRAMENTA) do
      fora_do_laco { @ligacao.executar(chamada['name'], chamada['arguments'], chamada['call_id']) }
    end
  rescue Async::TimeoutError
    [DEMOROU, nil]
  rescue StandardError => e
    Rails.logger.error("[voz] ferramenta call=#{@call_id} #{e.class}")
    [{ erro: 'a ferramenta falhou' }.to_json, nil]
  ensure
    @ferramenta_rodando = false
    @ultima_atividade = relogio
  end

  # 10 s de silêncio: "Você ainda está aí?". Mais 10 s: despedida e fim. Enquanto o cliente fala (entre o início e o
  # fim da fala dele), não é silêncio, por mais longa que seja a fala.
  def vigiar_silencio
    loop do
      sleep 1
      @encerrar = true if @despedir && relogio - @despedir_desde > PRAZO_DA_DESPEDIDA
      next if ninguem_em_silencio? || relogio - @ultima_atividade < SILENCIO

      despedida = @perguntou_do_silencio
      enviar_ia(Autonomia::Agents::Voz::Sessao.orientar(despedida ? DESPEDIDA_DO_SILENCIO : PERGUNTA_DO_SILENCIO, despedida: despedida))
      despedir! if despedida
      @perguntou_do_silencio = true
      @ultima_atividade = relogio
    end
  end

  def despedir!
    @despedir = true
    @despedir_desde = relogio
  end

  # A agente fala, o cliente fala, a despedida está a caminho ou uma ferramenta roda: não é silêncio.
  def ninguem_em_silencio?
    @saida.tocando? || @cliente_falando || @despedir || @ferramenta_rodando
  end

  def fala(lado, texto)
    return if texto.blank?

    segundos = segundos_de_ligacao
    fora_do_laco { @ligacao.fala(lado, texto, segundos) }
  end

  def custo(modelo, usage)
    return if usage.blank?

    fora_do_laco { @ligacao.custo(modelo, usage) }
  end
end
