require 'async'

# O motor de voz da agente quando quem fala é o GPT-Live (#3659). Responde ao mesmo contrato do MotorDeVoz::Realtime
# (os pedidos e os eventos estão descritos lá) e guarda tudo o que é do Live: os nomes dos eventos, as mensagens
# (montadas em Voz::SessaoLive) e as quatro coisas que o Live não diz e a Ponte espera ouvir.
#
# 1. Onde a fala começa e termina. A saída do Live é contínua, com o silêncio junto e sem nome de fala: a FalaContinua
#    deixa passar só a fala, e cada uma ganha um número (`live-1`, `live-2`…). O áudio chega em tempo real, em pedaços
#    de 100 ms que atrasam: nas provas de 10 e 11/12/2026 (73 sessões, 10,5 mil pedaços com voz) o intervalo entre dois
#    pedaços foi de 100 ms na mediana, 173 no p95 e 263 no p99. Com 100 ms de colchão, 79% das falas teriam uma pausa
#    no meio da voz; com COLCHAO_MS, 23%, ao custo de 200 ms a mais no começo de cada fala.
# 2. Quando o cliente fala. O Live não avisa: a transcrição dele é o sinal (nas provas, cada pedaço chegou de 0,5 a
#    0,7 s depois do áudio, e nenhum com a entrada em silêncio ou só com ruído). O
#    `comecou_a_falar` sai com SEM_CORTAR, porque no Live quem decide parar de falar é o modelo e a Ponte não esvazia a
#    fila. O `parou_de_falar` sai depois de PAUSA_DO_CLIENTE sem transcrição nova, ou antes, quando a agente toma a vez
#    (começa a falar ou delega): ele desfaz o pedido de encerrar na Ponte, e não pode chegar depois do encerrar que a
#    própria fala do cliente provocou. Por isso, com a agente na vez, cada pedaço da transcrição do cliente (ele
#    falando por cima) sai como começo e fim juntos. O pedaço que chega atrasado, dito antes de a agente tomar a vez,
#    não conta (TempoDaSessao, #3673): ela já o tinha ouvido, e ele desfaria o encerrar e o "falou" da despedida. O
#    texto dele vai para a transcrição, e a fala transcrita diz à Ponte que a voz do cliente chegou (não é "sem som").
# 3. Quando a resposta termina. O Live não tem "resposta": o `respondeu` é montado aqui.
#    - As ferramentas pedidas pelo backend saem juntas, quando a resposta dele termina (ApoioDoLive).
#    - Na vez nova do cliente sai um `respondeu` vazio, que zera o "falou nesta resposta" da Ponte: quando o backend
#      pede para encerrar, "falou" quer dizer "a agente falou desde que o cliente falou" (a despedida). Nas provas de
#      11/12/2026 a ordem foi: o cliente se despede, a voz delega, começa a se despedir (0,1 a 0,4 s depois) e só então
#      o backend pede o encerrar (0,5 a 0,9 s depois de delegado). A outra ordem (despede-se e depois delega) dá no
#      mesmo: o que zera é a fala do cliente, não a delegação.
#    - Depois de `orientar(..., despedida: true)`, o fim da fala seguinte da agente sai como `respondeu` de despedida
#      (a seguinte: a que estava no meio quando o pedido chegou não é a despedida). O cliente que fala antes desarma.
# 4. A saudação. É um clipe gravado na voz do agente (SaudacaoGravada), que a Ponte toca. Enquanto ele toca, a sessão
#    recebe silêncio no lugar do áudio do cliente e o que o modelo disser não passa; `saudou` conta ao modelo o que foi
#    dito e abre a escuta. Enquanto o clipe é buscado, a conexão segue sendo lida (BuscaDaSaudacao, #3673).
#
# O uso: o Live cobra por segundo de sessão (UsoDoLive); o backend, por token (ApoioDoLive).
class Waha::Ligacoes::Ia::MotorDeVoz::Live
  include Waha::Ligacoes::Ia::MotorDeVoz::FalasDoLive

  Sessao = Autonomia::Agents::Voz::SessaoLive
  FalaContinua = Waha::Ligacoes::Ia::MotorDeVoz::FalaContinua
  ApoioDoLive = Waha::Ligacoes::Ia::MotorDeVoz::ApoioDoLive
  SEM_CORTAR = Waha::Ligacoes::Ia::EventosDaVoz::SEM_CORTAR
  PAUSA_DO_CLIENTE = 1.5
  COLCHAO_MS = 300
  RELOGIO = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
  EVENTOS = {
    'session.output_audio.delta' => :audio_da_agente,
    'session.output_transcript.delta' => :texto_da_agente,
    'session.input_transcript.delta' => :texto_do_cliente,
    'session.delegation.created' => :delegou,
    'response.event' => :do_apoio,
    'session.usage.updated' => :usou,
    'session.closed' => :fechou,
    'error' => :errou
  }.freeze

  def self.endereco(chave)
    Sessao.endereco(chave)
  end

  def self.cabecalhos(chave)
    Autonomia::Agents::Voz::Sessao.cabecalhos(chave)
  end

  def initialize(conexao, relogio: RELOGIO)
    @conexao = conexao
    @relogio = relogio
    @fala = FalaContinua.new(colchao_ms: COLCHAO_MS)
    @apoio = ApoioDoLive.new
    @uso = Waha::Ligacoes::Ia::MotorDeVoz::UsoDoLive.new(relogio)
    @do_cliente = +''
    @da_agente = +''
    @tempo = Waha::Ligacoes::Ia::MotorDeVoz::TempoDaSessao.new
  end

  # `apoio`: a instrução do backend das ferramentas (Voz::Instrucao.do_apoio).
  def configurar(agent:, instrucoes:, ferramentas:, apoio:)
    @conexao.enviar_json(Sessao.iniciar(agent: agent, instrucoes: instrucoes, ferramentas: ferramentas, apoio: apoio))
  end

  # Espera a sessão começar (chave recusada, sem crédito ou instrução grande demais aparecem aqui) e devolve a
  # saudação já gravada, que o bloco busca: { fala:, audio: } (sem `audio` se não há gravação), { recusa: } ou {}.
  def saudar(texto, &)
    recusa = esperar_o_inicio
    return recusa if recusa

    @saudando = true
    manter_a_entrada
    Waha::Ligacoes::Ia::MotorDeVoz::BuscaDaSaudacao.new(@conexao, @uso, @tempo).saudacao(texto, &)
  end

  # A saudação acabou de tocar para o cliente: o modelo fica sabendo o que "disse" e passa a ouvir.
  def saudou(fala)
    @saudando = false
    @conexao.enviar_json(Sessao.saudou(fala))
  end

  # O áudio do cliente, PCM 16 kHz como vem do motor WAHA (a taxa da sessão: nada é reamostrado).
  def enviar_audio(pcm)
    @entrada_da_ponte = true
    contar_a_entrada(pcm)
    @conexao.enviar_json(Sessao.audio(@saudando ? "\x00".b * pcm.bytesize : pcm))
  end

  # `lembrete` não muda nada aqui: no Live a orientação entra na hora, sem fila.
  def orientar(orientacao, despedida: false, lembrete: false) # rubocop:disable Lint/UnusedMethodArgument
    @despedida = @fala.numero + 1 if despedida
    @conexao.enviar_json(Sessao.orientar(orientacao))
  end

  # No Live quem para de falar é o modelo: não há o que cortar.
  def interrompeu(_fala = nil, _tocado = nil); end

  # Devolvida a última saída da rodada, o backend segue sozinho: no Live a rodada tem de se concluir sempre, também
  # quando a Ponte não manda `seguir` (a ferramenta de encerrar). Por isso `seguir` aqui não tem o que fazer.
  def devolver(id, saida)
    @conexao.enviar_json(Sessao.saida_da_ferramenta(id, saida))
    @conexao.enviar_json(Sessao.seguir) if @apoio.devolveu
  end

  def seguir; end

  # No Live o lembrete não espera a vez (`orientar`): nada a esquecer.
  def esquecer_lembrete; end

  # O que o cliente mandou no WhatsApp: o modelo fica sabendo, sem falar por causa disso (quem pede a fala é a Ponte).
  def chegou(itens)
    itens.flat_map { |item| Sessao.chegou(item) }.each { |mensagem| @conexao.enviar_json(mensagem) }
  end

  def ler
    evento = @conexao.ler
    return if evento.nil?
    return [] unless evento.is_a?(Hash)

    metodo = EVENTOS[evento['type']]
    cliente_calou_no_prazo + (metodo ? send(metodo, evento) : [])
  end

  # Devolve o que ainda havia a contar: as falas no meio e o resto do uso.
  def fechar
    @entrada_da_ponte = true
    eventos = fala_do_cliente + fala_da_agente + @uso.resto
    encerrar_a_sessao
    @conexao.fechar
    eventos
  end

  private

  def esperar_o_inicio
    while (evento = @conexao.ler)
      next unless evento.is_a?(Hash)
      return { recusa: recusa(evento['error']) } if evento['type'] == 'error'
      next unless evento['type'] == 'session.started'

      @uso.comecou
      return
    end
    {}
  end

  def recusa(erro)
    { codigo: erro.to_h['code'], motivo: Autonomia::Agents::Voz::Parada.motivo_do_erro(erro) }
  end

  # Enquanto a Ponte não manda o áudio do cliente (a ligação ainda toca), a sessão recebe silêncio, como nas provas: a
  # entrada do Live nunca para. Só dentro do laço da Ponte; para sozinha quando o áudio do cliente chega, ou ao fechar.
  def manter_a_entrada
    Async::Task.current?&.async do
      until @entrada_da_ponte
        @conexao.enviar_json(Sessao.audio(Sessao::MUDO))
        contar_a_entrada(Sessao::MUDO)
        sleep 0.1
      end
    rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, SystemCallError
      nil
    end
  end

  def audio_da_agente(evento)
    pcm = @tempo.saida(evento)
    return [] if @saudando

    pcm, marco = @fala.passar(pcm)
    marcar_a_voz(pcm)
    @tempo.agente_falou if marco == :comecou
    eventos = marco == :comecou ? cliente_calou + fala_do_cliente : []
    eventos << [:falou, pcm, @fala.id] if pcm
    marco == :terminou ? eventos + fala_terminou : eventos
  end

  def fala_terminou
    eventos = fala_do_cliente + fala_da_agente
    return eventos unless @despedida && @fala.numero >= @despedida

    @despedida = nil
    eventos << [:respondeu, { despedida: true, chamadas: [] }]
  end

  def texto_da_agente(evento)
    @da_agente << evento['delta'].to_s
    []
  end

  def texto_do_cliente(evento)
    cliente_por_cima(evento) + vez_do_cliente(evento)
  end

  def vez_do_cliente(evento)
    @do_cliente << evento['delta'].to_s
    @fim_do_cliente = [@fim_do_cliente.to_i, evento['end_ms']].max if evento['end_ms'].is_a?(Numeric)
    # O atrasado com o backend trabalhando vai gravado já: pode ser o "sim" que a ferramenta pedida vai ler (#3988).
    return @apoio.ocupado? ? fala_do_cliente : [] if @tempo.atrasada?(evento['end_ms'])

    @despedida = nil
    return [[:comecou_a_falar, SEM_CORTAR], [:parou_de_falar]] if @fala.falando? || @apoio.ocupado?

    @ouviu_em = @relogio.call
    return [] if @cliente_falando

    @cliente_falando = true
    [[:comecou_a_falar, SEM_CORTAR], [:respondeu, { despedida: false, chamadas: [] }]]
  end

  def cliente_calou_no_prazo
    return [] unless @cliente_falando && @relogio.call - @ouviu_em >= PAUSA_DO_CLIENTE

    cliente_calou + fala_do_cliente
  end

  def cliente_calou
    return [] unless @cliente_falando

    @cliente_falando = false
    [[:parou_de_falar]]
  end

  # O id da delegação (#3848): cada uma tem a sua, e as respostas do backend vêm com ele (`delegation_id`).
  def delegou(evento)
    @tempo.agente_delegou(evento['offset_ms'])
    @apoio.delegou
    cliente_calou + fala_do_cliente + [[:delegou, evento.dig('delegation', 'id')]]
  end

  # A resposta final do backend, no meio de uma fala, fecha o que já foi dito e parte a fala (FalaContinua#partir).
  def do_apoio(evento)
    eventos = @apoio.chegou(evento['event'].to_h, evento['delegation_id'])
    return eventos unless eventos.assoc(:apoio_voltou) && @fala.falando?

    dita = fala_da_agente
    @fala.partir
    eventos + dita
  end

  def errou(evento)
    ApoioDoLive.erro(evento['error'])
  end

  def usou(evento)
    @uso.avisou(evento.dig('usage', 'seconds'))
  end

  def fechou(evento)
    @uso.fechou(evento.dig('usage', 'seconds'))
  end

  def encerrar_a_sessao
    @conexao.enviar_json(Sessao.fechar)
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, SystemCallError
    nil
  end
end
