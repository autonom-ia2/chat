# O que a Ponte faz com cada evento do motor de voz durante a ligação (#3530, contrato v1 §2.5, §4, §5, §9 e §10): a fala
# da agente vai para a Saida, a fala do cliente por cima corta a resposta, as ferramentas rodam no Rails, as falas
# transcritas vão para o cartão "ao vivo" e o uso de cada resposta vira custo. Também vigia o silêncio do cliente.
#
# Os eventos chegam já traduzidos pelo motor de voz (#3656; MotorDeVoz::Realtime descreve cada um): aqui não há nome de
# evento nem formato de mensagem de modelo nenhum.
module Waha::Ligacoes::Ia::EventosDaVoz
  PRAZO_DA_FERRAMENTA = 20
  # Os eventos do motor de voz; cada um é tratado pelo método de mesmo nome.
  EVENTOS = %i[falou fala custo comecou_a_falar parou_de_falar respondeu errou sem_credito].freeze
  SEM_CORTAR = :sem_cortar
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

  # O motor de voz fechou: se nada mais tinha acabado a ligação, ela caiu.
  def ouvir_voz
    while (eventos = @voz.ler)
      eventos.each { |evento| tratar(*evento) }
    end
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, Errno::ECONNRESET
    nil
  ensure
    terminar(:ia_caiu)
  end

  # Todo pedido da Ponte ao motor de voz passa por aqui: a conexão que caiu no meio termina a ligação.
  def para_a_voz
    yield @voz
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, Errno::ECONNRESET, Errno::EPIPE
    terminar(:ia_caiu)
  end

  def tratar(nome, *dados)
    send(nome, *dados) if EVENTOS.include?(nome)
  end

  # O que o motor de voz ainda tinha a contar ao fechar (a fala no meio, o resto do uso). Uma falha aqui não impede o fim
  # da ligação.
  def ultimos_eventos(eventos)
    Array(eventos).each { |evento| tratar(*evento) }
  rescue StandardError => e
    Rails.logger.error("[voz] últimos eventos call=#{@call_id} #{e.class}")
  end

  def falou(pcm, fala)
    @falou_na_resposta = true
    @saida.acrescentar(pcm, fala)
  end

  # O motor de voz ouviu o cliente: o áudio dele chega (#3606 V6, "sem som" é nunca ter ouvido). `modo`: o motor em que
  # é o modelo quem para de falar (o GPT-Live, #3659) manda SEM_CORTAR, e a fila da agente não esvazia.
  def comecou_a_falar(modo = nil)
    @cliente_falando = true
    @cliente_falou = true
    @vez_do_cliente = @vez_do_cliente.to_i + 1
    cliente_falou(interrompe: modo != SEM_CORTAR)
  end

  def parou_de_falar
    @cliente_falando = false
    cliente_falou(interrompe: false)
  end

  # Um erro que não para a conversa (um corte fora de hora, por exemplo).
  def errou(codigo)
    Rails.logger.warn("[voz] OpenAI call=#{@call_id} code=#{codigo}")
  end

  # O crédito da chave acabou no meio da ligação (#3606 V1/P3): a agente ficaria muda até o cliente desistir. Termina
  # como "sem crédito", e o fim ruim leva o cliente para o WhatsApp e avisa a equipe.
  def sem_credito
    terminar(:sem_credito)
  end

  # O cliente falou por cima: a fila da agente esvazia e o motor de voz corta a resposta no ponto que o cliente ouviu.
  # Se ela estava se despedindo, a conversa continua: a despedida cortada não desliga.
  def cliente_falou(interrompe:)
    @ultima_atividade = relogio
    @perguntou_do_silencio = false
    @despedir = false
    @encerrar = false
    para_a_voz { |voz| voz.interrompeu(*@saida.interromper) } if interrompe
  end

  def respondeu(resposta)
    falou = @falou_na_resposta
    @falou_na_resposta = false
    # Só a resposta da despedida (pedida com `despedida: true`) encerra: completa ou recusada no meio. Outra resposta
    # que termina depois (a pergunta do silêncio atrasada) não. Cortada pelo cliente não chega aqui com @despedir
    # (cliente_falou já o desligou).
    @encerrar = true if @despedir && resposta[:despedida]
    return if resposta[:chamadas].empty?
    return responder(resposta[:chamadas], falou) unless resposta[:sem_esperar]

    responder_sem_esperar(resposta[:chamadas], falou)
  end

  # `sem_esperar` (o GPT-Live, #3659): a agente segue falando ("um momento") enquanto as ferramentas rodam, então a
  # leitura do motor de voz não pode ficar presa nelas. Rodam numa tarefa ao lado; a falha delas derruba como a de
  # qualquer parte da ligação. Como a conversa anda enquanto isso, o encerrar vale pelo que aconteceu até a ferramenta
  # voltar: o cliente que falou no meio desfaz o pedido, e a despedida dita no meio conta como dita.
  def responder_sem_esperar(chamadas, falou)
    Async::Task.current.async do
      vez = @vez_do_cliente
      encerra = chamadas.map { |chamada| devolver(chamada) }.include?(:encerrar)
      next para_a_voz(&:seguir) if !encerra || vez != @vez_do_cliente

      encerrar_depois_de_despedir(falou || @falou_na_resposta)
    rescue StandardError => e
      Rails.logger.error("[voz] ferramentas call=#{@call_id} #{e.class}")
      terminar(:ia_caiu)
    end
  end

  # Cada ferramenta roda no Rails, com prazo; o motor de voz recebe as saídas e segue falando. Quando a agente encerra,
  # a ligação desliga depois que a despedida tocar; se ela ainda não se despediu nesta resposta, despede-se antes.
  def responder(chamadas, falou)
    encerra = chamadas.map { |chamada| devolver(chamada) }.include?(:encerrar)
    return para_a_voz(&:seguir) unless encerra

    encerrar_depois_de_despedir(falou)
  end

  def encerrar_depois_de_despedir(falou)
    return @encerrar = true if falou

    despedir!
    para_a_voz { |voz| voz.orientar(DESPEDIDA, despedida: true) }
  end

  def devolver(chamada)
    saida, acao = executar(chamada)
    para_a_voz { |voz| voz.devolver(chamada[:id], saida.to_s) }
    acao
  end

  # Passado o prazo, a ferramenta pode seguir rodando no Rails (a thread não é interrompida) e ter feito o que devia: a
  # agente não pode repetir. Enquanto ela roda, o silêncio não conta.
  def executar(chamada)
    @ferramenta_rodando = true
    Async::Task.current.with_timeout(PRAZO_DA_FERRAMENTA) do
      fora_do_laco { @ligacao.executar(chamada[:nome], chamada[:argumentos], chamada[:id]) }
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
      para_a_voz { |voz| voz.orientar(despedida ? DESPEDIDA_DO_SILENCIO : PERGUNTA_DO_SILENCIO, despedida: despedida) }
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

  # A fala transcrita do cliente também prova que a voz dele chegou (#3673): no GPT-Live, o pedaço que chega depois de a
  # agente tomar a vez não vira `comecou_a_falar`, para não desfazer o encerrar, mas a fala sai antes do fim da ligação.
  def fala(lado, texto)
    return if texto.blank?

    @cliente_falou = true if lado == 'cliente'
    segundos = segundos_de_ligacao
    fora_do_laco { @ligacao.fala(lado, texto, segundos) }
  end

  def custo(modelo, usage)
    return if usage.blank?

    fora_do_laco { @ligacao.custo(modelo, usage) }
  end
end
