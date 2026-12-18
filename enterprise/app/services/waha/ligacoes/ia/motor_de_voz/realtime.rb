# O motor de voz da agente quando quem fala é a OpenAI Realtime (#3656). Tudo o que é da Realtime mora aqui: os nomes dos
# eventos, as mensagens (montadas em Voz::Sessao), o áudio em base64 a 24 kHz e o corte da fala (com os pedaços da fala
# cortada que ainda chegam). A Ponte só conhece o que está descrito abaixo; outro motor de voz que responda do mesmo
# jeito entra no lugar deste. (Na ponte, "motor" sozinho é o motor WAHA, de onde vem o áudio do cliente; este é o "motor
# de voz".)
#
# Abrir: `endereco` (consulta o DNS, então fora do laço) e `cabecalhos`. A Ponte abre a Conexao e a entrega aqui.
#
# O que a Ponte pede: `configurar`, `saudar`, `saudou`, `enviar_audio`, `orientar`, `interrompeu`, `devolver` e `seguir`
# (ferramentas), `chegou` (mensagens do WhatsApp) e `fechar` (que devolve os últimos eventos).
#
# O que a Ponte recebe de `ler`: os eventos já traduzidos, cada um `[nome, *dados]` (o que ela faz com cada um está em
# EventosDaVoz):
#   [:falou, pcm, fala]                       um pedaço da fala da agente, PCM 16 kHz; `fala` identifica a fala no corte
#   [:fala, lado, texto, fala]                uma fala inteira, transcrita ('agente' ou 'cliente'); da agente, com o mesmo
#                                             `fala` dos pedaços dela
#   [:custo, modelo, usage]                   o uso a cobrar
#   [:comecou_a_falar] e [:parou_de_falar]    o cliente; com [:comecou_a_falar, :sem_cortar] a fila da agente não esvazia
#   [:respondeu, { despedida:, chamadas: }]   a agente terminou uma resposta; chamadas: [{ nome:, argumentos:, id: }]
#                                             (a Ponte as roda ao lado, sem prender a leitura)
#   [:errou, codigo]                          um erro da OpenAI que não para a conversa
#   [:sem_credito]                            o crédito da chave acabou
#
# Uma resposta por vez (#3642). Com a leitura solta enquanto a ferramenta roda, o cliente pode falar e a Realtime
# responder sozinha; a orientação e o `seguir` pedidos com uma resposta no ar dariam erro e se perderiam. Eles esperam o
# fim dela: o `seguir` antes, e da orientação só a última. O pedido recusado por haver resposta no ar volta para a vez.
class Waha::Ligacoes::Ia::MotorDeVoz::Realtime
  Audio = Waha::Ligacoes::Ia::Audio
  Sessao = Autonomia::Agents::Voz::Sessao
  EVENTOS = {
    'response.output_audio.delta' => :falou,
    'response.output_audio_transcript.done' => :falou_tudo,
    'conversation.item.input_audio_transcription.completed' => :ouviu,
    'input_audio_buffer.speech_started' => :comecou_a_falar,
    'input_audio_buffer.speech_stopped' => :parou_de_falar,
    'response.function_call_arguments.done' => :pediu_ferramenta,
    'response.created' => :comecou_a_responder,
    'response.done' => :respondeu,
    'error' => :errou
  }.freeze
  NO_AR = 'conversation_already_has_active_response'.freeze

  def self.endereco(chave)
    Sessao.endereco(chave)
  end

  def self.cabecalhos(chave)
    Sessao.cabecalhos(chave)
  end

  def initialize(conexao)
    @conexao = conexao
    @chamadas = []
    @resto = ''.b
    @cortadas = Set.new # falas cortadas pelo cliente: o resto delas que ainda chega não toca
    @na_vez = {} # o `seguir` e a orientação à espera do fim da resposta no ar
  end

  def configurar(agent:, instrucoes:, ferramentas:)
    @conexao.enviar_json(Sessao.configurar(agent: agent, instrucoes: instrucoes, ferramentas: ferramentas))
  end

  # Pede a fala de abertura com as palavras dadas e espera por ela. Devolve só o que houver de:
  #   audio:  a fala em PCM 16 kHz, quando a resposta veio completa;
  #   fala:   o que foi dito (a transcrição);
  #   custo:  [modelo, usage] da resposta, quando ela terminou;
  #   recusa: { codigo:, motivo: } quando a OpenAI recusou (motivo de Voz::Parada, ou nil se o erro não para a agente).
  # {} se a OpenAI fechou antes de terminar.
  def saudar(texto)
    @conexao.enviar_json(Sessao.falar(texto))
    audio = ''.b
    fala = nil
    while (evento = @conexao.ler)
      next unless evento.is_a?(Hash)

      case evento['type']
      when 'error' then return { recusa: recusa(evento['error']) }
      when 'response.done' then return saudacao_pronta(audio, fala, evento['response'].to_h)
      when 'response.output_audio.delta' then audio << Base64.decode64(evento['delta'].to_s)
      when 'response.output_audio_transcript.done' then fala = evento['transcript']
      end
    end
    {}
  end

  # A saudação acabou de tocar para o cliente. A Realtime já sabe o que disse: nada a fazer.
  def saudou(_fala); end

  # O áudio do cliente, PCM 16 kHz como vem do motor WAHA.
  def enviar_audio(pcm)
    @conexao.enviar_json(type: 'input_audio_buffer.append', audio: Base64.strict_encode64(Audio.subir(pcm)))
  end

  # A agente fala seguindo uma orientação do sistema. Com `despedida: true`, o `respondeu` dessa fala volta marcado.
  # `lembrete`: o lembrete de espera de uma ferramenta (EsperaDaFerramenta) espera a vez à parte, por último, e cai
  # quando a ferramenta volta: nunca toma o lugar de outra orientação nem sai depois do resultado.
  def orientar(orientacao, despedida: false, lembrete: false)
    pedir(lembrete ? :lembrete : :orientar, Sessao.orientar(orientacao, despedida: despedida))
  end

  # O cliente falou por cima e a fila da Saida esvaziou. `fala` e `tocado` (ms) dizem qual fala tocava e quanto dela o
  # cliente ouviu, para a Realtime cortar a resposta no mesmo ponto; sem eles, nada da Realtime tocava (silêncio ou a
  # saudação). A fala que ainda chegava também fica cortada: os pedaços dela já a caminho não voltam à fila.
  def interrompeu(fala = nil, tocado = nil)
    @cortadas << @fala_chegando if @fala_chegando
    return if fala.nil?

    @cortadas << fala
    @conexao.enviar_json(type: 'conversation.item.truncate', item_id: fala, content_index: 0, audio_end_ms: tocado)
  end

  # A saída de uma ferramenta pedida num `respondeu`. Depois de devolver todas, `seguir` faz a agente continuar.
  def devolver(id, saida)
    @conexao.enviar_json(type: 'conversation.item.create', item: { type: 'function_call_output', call_id: id, output: saida })
  end

  def seguir
    esquecer_lembrete
    pedir(:seguir, { type: 'response.create' })
  end

  # A espera acabou por fora (a leitura do que o cliente mandou, #3711): o lembrete que esperava a vez não sai mais.
  def esquecer_lembrete
    @na_vez.delete(:lembrete)
  end

  # O que o cliente mandou no WhatsApp durante a ligação, já como itens da conversa (Voz::ChegouNaLigacao).
  def chegou(itens)
    itens.each { |item| @conexao.enviar_json(type: 'conversation.item.create', item: item) }
  end

  # Os próximos eventos, já traduzidos ([] quando o que chegou não interessa à Ponte); nil quando a OpenAI fechou.
  def ler
    evento = @conexao.ler
    return if evento.nil?

    evento.is_a?(Hash) ? traduzir(evento) : []
  end

  def traduzir(evento)
    metodo = EVENTOS[evento['type']]
    metodo ? send(metodo, evento) : []
  end

  # Devolve os últimos eventos, como todo motor de voz: aqui, nenhum.
  def fechar
    @conexao.fechar
    []
  end

  private

  # Sem resposta no ar, o pedido sai agora (e a resposta já conta como no ar, até a Realtime dizer o contrário); com
  # uma, espera a vez.
  def pedir(tipo, mensagem)
    return if tipo == :lembrete && @na_vez.key?(:seguir)
    return @na_vez[tipo] = mensagem if @respondendo

    @respondendo = true
    @criada = false
    @ultimo = [tipo, mensagem]
    @conexao.enviar_json(mensagem)
  end

  # O fim de uma resposta é a vez do próximo pedido: o `seguir` primeiro (a saída da ferramenta), depois a orientação,
  # e o lembrete de espera por último.
  def proximo_da_vez
    tipo = %i[seguir orientar lembrete].find { |nome| @na_vez.key?(nome) }
    pedir(tipo, @na_vez.delete(tipo)) if tipo
  end

  def comecou_a_responder(_evento)
    @respondendo = true
    @criada = true
    []
  end

  def saudacao_pronta(audio, fala, resposta)
    pronta = { fala: fala, custo: [Sessao.modelo, resposta['usage']] }
    return pronta.merge(recusa: recusa(resposta['status_details'].to_h['error'])) if resposta['status'] == 'failed'
    return pronta if resposta['status'] != 'completed'

    inteiros = audio.bytesize - (audio.bytesize % Audio::BLOCO_DA_DESCIDA)
    pronta.merge(audio: Audio.descer(audio.byteslice(0, inteiros)))
  end

  # `erro`: o `error` do evento `error` da Realtime, ou o do `status_details` da resposta que falhou.
  def recusa(erro)
    { codigo: erro.to_h['code'], motivo: Autonomia::Agents::Voz::Parada.motivo_do_erro(erro) }
  end

  def falou(evento)
    [[:falou, descer(evento['delta'], evento['item_id']), evento['item_id']]]
  end

  def falou_tudo(evento)
    [[:fala, 'agente', evento['transcript'], evento['item_id']]]
  end

  def ouviu(evento)
    [[:fala, 'cliente', evento['transcript']], [:custo, Sessao::TRANSCRICAO, evento['usage']]]
  end

  # A detecção de voz da OpenAI ouviu o cliente.
  def comecou_a_falar(_evento)
    [[:comecou_a_falar]]
  end

  def parou_de_falar(_evento)
    [[:parou_de_falar]]
  end

  # As ferramentas pedidas chegam antes do fim da resposta: esperam por ele, e vão juntas no `respondeu`.
  def pediu_ferramenta(evento)
    @chamadas << { nome: evento['name'], argumentos: evento['arguments'], id: evento['call_id'] }
    []
  end

  # A resposta que falha por falta de crédito (#3606 V1/P3) não vira `respondeu`: a ligação termina ali.
  # `despedida` é a marca que `orientar` pôs na resposta (metadata, que volta no response.done).
  def respondeu(evento)
    resposta = evento['response'].to_h
    custo = [:custo, Sessao.modelo, resposta['usage']]
    return [custo, [:sem_credito]] if resposta['status'] == 'failed' && sem_credito?(resposta.dig('status_details', 'error'))

    chamadas = @chamadas
    @chamadas = []
    @respondendo = false
    proximo_da_vez
    [custo, [:respondeu, { despedida: resposta.dig('metadata', 'despedida') == 'sim', chamadas: chamadas }]]
  end

  # O pedido recusado por haver uma resposta no ar volta para a vez. Outro erro com o pedido ainda sem resposta criada
  # foi a recusa dele: a vez fica livre.
  def errou(evento)
    resposta_no_ar(evento.dig('error', 'code'))
    eventos = [[:errou, evento.dig('error', 'code')]]
    eventos << [:sem_credito] if sem_credito?(evento['error'])
    eventos
  end

  def resposta_no_ar(codigo)
    if codigo == NO_AR
      tipo, mensagem = @ultimo
      @na_vez[tipo] ||= mensagem if tipo
      @respondendo = true
    elsif @respondendo && !@criada
      @respondendo = false
      proximo_da_vez
    end
  end

  def sem_credito?(erro)
    [erro.to_h['code'], erro.to_h['type']].compact.map(&:to_s).intersect?(Crm::Ai::ResponsesClient::Error::SEM_CREDITO)
  end

  # Um pedaço da fala `fala` (24 kHz, base64) em PCM 16 kHz; vazio se ela foi cortada. Só blocos inteiros descem: o
  # resto espera o próximo pedaço da mesma fala.
  def descer(base64, fala)
    return ''.b if @cortadas.include?(fala)

    @resto = ''.b if fala != @fala_chegando
    @fala_chegando = fala
    bruto = @resto + Base64.decode64(base64.to_s)
    inteiro = bruto.bytesize - (bruto.bytesize % Audio::BLOCO_DA_DESCIDA)
    @resto = bruto.byteslice(inteiro..) || ''.b
    Audio.descer(bruto.byteslice(0, inteiro))
  end
end
