# O que a Ponte faz com cada evento do motor de voz durante a ligação (#3530, contrato v1 §2.5, §4, §5, §9 e §10): a fala
# da agente vai para a Saida, a fala do cliente por cima corta a resposta, as ferramentas rodam no Rails (com a espera
# delas, EsperaDaFerramenta, #3642), as falas transcritas vão para o cartão "ao vivo" e o uso de cada resposta vira custo.
# Também vigia o silêncio do cliente.
#
# Os eventos chegam já traduzidos pelo motor de voz (#3656; MotorDeVoz::Realtime descreve cada um): aqui não há nome de
# evento nem formato de mensagem de modelo nenhum.
module Waha::Ligacoes::Ia::EventosDaVoz
  include Waha::Ligacoes::Ia::EsperaDaFerramenta
  include Waha::Ligacoes::Ia::EsperaDoApoio

  # Os eventos do motor de voz; cada um é tratado pelo método de mesmo nome. Os do backend (delegou, apoio_voltou,
  # apoio_falhou) só o GPT-Live manda (EsperaDoApoio).
  EVENTOS = %i[falou fala custo comecou_a_falar parou_de_falar respondeu errou sem_credito delegou apoio_voltou
               apoio_falhou].freeze
  SEM_CORTAR = :sem_cortar
  SILENCIO = 10
  # A despedida pedida e nunca terminada (a OpenAI não respondeu): passado este prazo, a ligação encerra mesmo assim.
  PRAZO_DA_DESPEDIDA = 20
  # #3759: a agente que tinha prometido ver algo inventou andamento ("a seguradora ainda está respondendo"). Na cotação,
  # o silêncio costuma ser o cliente procurando uma data ou um documento (DA, 12/12).
  PERGUNTA_DO_SILENCIO = 'O cliente está calado há alguns segundos. Chame pelo nome, se souber, e pergunte numa frase curta ' \
                         'e natural se ele está te ouvindo. Se você tinha acabado de perguntar algo, diga que ele pode ' \
                         'responder com calma. Não fale de resposta pendente, de espera nem de nada que você não tem.'.freeze
  DESPEDIDA_DO_SILENCIO = 'O cliente continua em silêncio. Diga que vai encerrar a ligação, que ele pode chamar de novo ' \
                          'quando quiser, e se despeça em uma frase. Se você ficou de mandar algo por escrito, lembre que ' \
                          'chega aqui no WhatsApp.'.freeze
  # A agente pediu para desligar sem ter falado nada: a despedida vem antes (a prova de 09/12 desligou calada).
  MENSAGEM_NO_LOG = 300
  # As falas da agente com o começo guardado e a transcrição ainda por chegar.
  MAX_FALAS_ABERTAS = 20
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
    @agente_agiu_em = relogio
    guardar_o_inicio(fala)
    @saida.acrescentar(pcm, fala)
  end

  # O primeiro pedaço de cada fala da agente, pelo id que o motor dá a ela: quando chegou, se a agente esperava o sistema e, se o
  # cliente falou por cima, que foi cortada. Sai quando a fala chega transcrita (`fala`); a que nunca chega não fica para sempre.
  def inicio_das_falas
    @inicio_das_falas ||= {}
  end

  def guardar_o_inicio(fala)
    return if inicio_das_falas.key?(fala)

    inicio_das_falas.shift if inicio_das_falas.size >= MAX_FALAS_ABERTAS
    inicio_das_falas[fala] = { fala: fala, comecou: Time.current.to_f.round(3), espera: esperando_o_sistema? || nil }.compact
  end

  # A fala cortada pelo cliente não foi ouvida inteira, e não vale como a pergunta da emissão (#3988): a que tocava e as da fila. A que
  # já tocou inteira não é marcada, mesmo com a transcrição ainda por chegar. Já transcrita, a marca vai para a fala gravada.
  def marcar_cortadas(da_fila)
    abertas, gravadas = da_fila.partition { |fala| inicio_das_falas.key?(fala) }
    abertas.each { |fala| inicio_das_falas[fala][:cortada] = true }
    fora_do_laco { gravadas.each { |fala| @ligacao.fala_cortada(fala) } } if gravadas.any?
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
    @cliente_parou_em = relogio
    cliente_falou(interrompe: false)
  end

  # Um erro que não para a conversa (um corte fora de hora, por exemplo). A mensagem vai ao log curta (#3759: só o código
  # não dizia o que a OpenAI recusou).
  def errou(codigo, mensagem = nil)
    Rails.logger.warn("[voz] OpenAI call=#{@call_id} code=#{codigo} #{mensagem.to_s.squish.truncate(MENSAGEM_NO_LOG)}".rstrip)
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
    return unless interrompe

    descartadas = @saida.falas_na_fila
    cortada = @saida.interromper
    marcar_cortadas(descartadas)
    para_a_voz { |voz| voz.interrompeu(*cortada) }
  end

  def respondeu(resposta)
    falou = @falou_na_resposta
    @falou_na_resposta = false
    # Só a resposta da despedida (pedida com `despedida: true`) encerra: completa ou recusada no meio. Outra resposta
    # que termina depois (a pergunta do silêncio atrasada) não. Cortada pelo cliente não chega aqui com @despedir
    # (cliente_falou já o desligou).
    @encerrar = true if @despedir && resposta[:despedida]
    return if resposta[:chamadas].empty?

    Rails.logger.info("[voz] ferramentas pedidas call=#{@call_id} nomes=#{resposta[:chamadas].pluck(:nome).join(',')}")
    apoio_pediu_ferramentas
    responder(resposta[:chamadas], falou)
  end

  # A agente segue falando ("um momento", os lembretes da espera) e ouvindo enquanto as ferramentas rodam, nos dois
  # motores (#3659; na Realtime desde o #3642: a leitura presa deixava o "alô?" do cliente 5,5 s sem resposta). Rodam
  # numa tarefa ao lado; a falha delas derruba como a de qualquer parte da ligação. Como a conversa anda enquanto isso, o
  # encerrar vale pelo que aconteceu até a ferramenta voltar: o cliente que falou no meio desfaz o pedido, e a despedida
  # dita no meio conta como dita. Quando a agente encerra, a ligação desliga depois que a despedida tocar; se ela ainda
  # não se despediu, despede-se antes.
  def responder(chamadas, falou)
    Async::Task.current.async do
      vez = @vez_do_cliente
      encerra = chamadas.map { |chamada| devolver(chamada) }.include?(:encerrar)
      next seguir_o_apoio if !encerra || vez != @vez_do_cliente

      encerrar_depois_de_despedir(falou || @falou_na_resposta)
    rescue StandardError => e
      Rails.logger.error("[voz] ferramentas call=#{@call_id} #{e.class}")
      terminar(:ia_caiu)
    end
  end

  # Devolvidas as saídas, o modelo segue; no GPT-Live, quem segue é o backend, e a espera volta a ser a dele (EsperaDoApoio).
  def seguir_o_apoio
    para_a_voz(&:seguir)
    voltar_ao_apoio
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

  # A agente fala, o cliente fala, a despedida está a caminho, uma ferramenta roda ou o que o cliente mandou está sendo
  # lido (#3711): não é silêncio. A ferramenta que passou do teto não conta: a conversa já seguiu.
  def ninguem_em_silencio?
    @saida.tocando? || @cliente_falando || @despedir || esperando_o_sistema?
  end

  # A fala transcrita do cliente também prova que a voz dele chegou (#3673): no GPT-Live, o pedaço que chega depois de a
  # agente tomar a vez não vira `comecou_a_falar`, para não desfazer o encerrar, mas a fala sai antes do fim da ligação.
  # `id`: o da fala da agente, o mesmo dos pedaços dela (`falou`).
  # `tempo`: o fim da fala no relógio da sessão, quando o motor tem um (`fim_ms`, no Live).
  def fala(lado, texto, id = nil, tempo = nil)
    return if texto.blank?

    @cliente_falou = true if lado == 'cliente'
    segundos = segundos_de_ligacao
    inicio = (inicio_das_falas.delete(id) if id).to_h.merge(tempo.to_h)
    fora_do_laco { @ligacao.fala(lado, texto, segundos, inicio) }
  end

  def custo(modelo, usage)
    return if usage.blank?

    fora_do_laco { @ligacao.custo(modelo, usage) }
  end
end
