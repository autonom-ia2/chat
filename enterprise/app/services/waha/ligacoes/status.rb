# O `call.status` do motor (#3502, c2y-calls-1) vira o registro de ligação do painel (`Call`, provider waha).
#
# - ringing: cria o `Call` na conversa da linha da ligação (a que o conector da caixa já criou, LinhaDaConversa) e faz
#   tocar no painel. Sem a linha ainda, devolve :espera: o StatusJob guarda o toque e a linha, quando chega, o dispara
#   (Waha::Ligacoes::ToquePendente, #3506). O painel nunca cria contato nem conversa por conta própria (o conector cria,
#   e dois criando duplicariam o contato). Sem linha dentro do tempo do toque, a ligação toca só no celular, como antes.
#   Exceção (#3748): a caixa oficial com o WhatsApp Híbrido não tem conector, e o painel cria a linha pelo caminho da
#   caixa oficial (Waha::Ligacoes::LinhaDoHibrido).
# - completed, no_answer, rejected, failed: encerra o `Call` (o `reason` do motor vira o `end_reason`), avisa os
#   navegadores e acrescenta na linha quem atendeu e quanto durou. Fim que chega antes do toque deixa uma marca, para
#   o toque atrasado não fazer tocar uma ligação que já acabou.
# - in_progress: na recebida, quem marca é o atendimento pelo painel (Atendimento#atender), antes do motor avisar.
#   Durante a ligação, o motor avisa a espera e o lado extra (#3512): Passagem.do_motor segue a passagem e reenvia a
#   música que faltou. Vale também para a ligação feita.
# - Fim em espera (#3512, `onHold: true`): o cartão diz "O cliente desligou enquanto esperava", a linha guarda quanto
#   ele esperou, e quem recebia a passagem vê que ela não aconteceu.
# Ligação feita pelo atendente (#3509, `direction: outgoing`): o `Call` e a linha já existem (Waha::Ligacoes::Ligar).
# Nunca toca ninguém; in_progress marca que o cliente atendeu (o tempo conta daí); o fim põe o motivo na linha
# (Waha::Ligacoes::LinhaDeSaida). O aviso que chega antes do registro fica guardado em ordem
# (Waha::Ligacoes::AvisosDeSaida) e quem grava o registro o aplica: o Ligar pode levar mais de 30 s.
# Ligação de vídeo ou de grupo não é atendida pelo motor e não chega aqui com toque.
# Quem está ouvindo a ligação (#3890, `listeners`) vai para Waha::Ligacoes::Ouvintes.
class Waha::Ligacoes::Status
  TERMINAIS = Call::TERMINAL_STATUSES
  # O atendente caiu e não voltou, ou a ligação ficou sem som: na conversa, "A ligação caiu".
  CAIU = %w[agent_disconnected media_failed].freeze
  FIM_ANTES_DO_TOQUE_TTL = 10.minutes.to_i
  # #3508: o `recording` do motor vira o estado da gravação na conversa (Gravacao). `recording` e `none` não mostram nada.
  GRAVACAO = { 'pending' => 'a_caminho', 'skipped' => 'nao_gravada' }.freeze

  def initialize(inbox:, evento:)
    @inbox = inbox
    @evento = evento.to_h.stringify_keys
  end

  def perform
    return if fora_do_painel?

    resultado = seguir_a_ligacao
    registrar_gravacao
    registrar_ouvintes
    resultado
  end

  private

  # A ligação feita pelo atendente (#3509) segue o caminho dela; a gravação (#3508) vale para as duas.
  def seguir_a_ligacao
    return de_saida if @evento['direction'] == 'outgoing'

    case @evento['status']
    when 'ringing' then tocou
    when 'in_progress' then em_curso
    when *TERMINAIS then terminou
    end
  end

  # Vídeo, grupo, sem id, ou conta sem a flag: o painel não acompanha esta ligação.
  def fora_do_painel?
    return true if @evento['isVideo'] == true || @evento['isGroup'] == true || call_id.blank?

    !@inbox.account.feature_enabled?(Waha::Ligacoes::Chave::FLAG)
  end

  def call_id
    @evento['id'].to_s
  end

  def tocou
    # A chave da caixa desligada no painel: toca só no celular, mesmo que a sessão no motor ainda atenda.
    return unless Waha::Ligacoes::Caixa.ligada?(@inbox)
    return if registro.present?
    return perdida_no_hibrido if terminou_antes?

    linha = linha_da_ligacao
    return linha unless linha.is_a?(Message)

    call = criar(linha)
    return if call.nil?

    # O fim chegou entre a conferência acima e a criação: fecha já, sem tocar.
    return fechar_o_que_ja_acabou(call) if terminou_antes?

    marcar_conversa(call)
    tocar_com_a_agente(call)
    call
  end

  # A agente de IA da caixa atende agora ou depois de N toques, se ninguém da equipe atender antes (#3530). A decisão vem
  # antes do toque (o toque já leva quem atende e quando: o cartão nunca abre com "Recusar" numa ligação que ela atende),
  # e o atendimento dela só entra na fila depois do toque. Sem agente, ou com a decisão falhando, toca do mesmo jeito.
  def tocar_com_a_agente(call)
    Waha::Ligacoes::Ia::Decisao.new(call).agendar(antes_de_atender: -> { Waha::Ligacoes::Toque.new(call).tocar })
  end

  def em_curso
    call = registro
    Waha::Ligacoes::Passagem.do_motor(call, @evento) if call&.in_progress?
  end

  def fechar_o_que_ja_acabou(call)
    call.with_lock { Waha::Ligacoes::Fim.encerrar!(call, 'no_answer', end_reason: Waha::Ligacoes::Fim::FORA_DO_MOTOR) unless call.terminal? }
    nil
  end

  # #3748: o fim chegou antes do toque. Na caixa WAHA comum, o conector já escreve a linha "perdida"; no Híbrido, o painel.
  def perdida_no_hibrido
    Waha::Ligacoes::LinhaDoHibrido.perdida!(@inbox, call_id, @evento['from']) if hibrida?
    nil
  end

  def criar(linha)
    Call.create!(account: @inbox.account, inbox: @inbox, conversation: linha.conversation, contact: linha.conversation.contact,
                 message: linha, provider: :waha,
                 direction: :incoming, provider_call_id: call_id, status: 'ringing', meta: { 'initiated_at' => Time.zone.now.to_i })
  rescue ActiveRecord::RecordNotUnique
    # O mesmo toque processado duas vezes ao mesmo tempo: o outro já criou e já fez tocar.
    nil
  end

  def terminou
    call = registro
    return marcar_fim_antes_do_toque if call.nil?

    passagem = nil
    encerrado = call.with_lock do
      next false if call.terminal?

      passagem = Waha::Ligacoes::Passagem.de(call)
      encerrar!(call)
      Waha::Ligacoes::Fim.pedir_o_resumo_das_falas(call) # #3606 (P6): o cliente desligou a ligação da agente de IA
      true
    end
    return unless encerrado

    avisar_fim(call)
    Waha::Ligacoes::Passagem.acabou(call, passagem)
    acrescentar_na_linha(call)
  end

  def encerrar!(call)
    duracao = @evento['durationSeconds'].presence&.to_i
    duracao ||= (Time.current - call.started_at).to_i if call.in_progress? && call.started_at
    @esperou = esperou(call)
    call.update!(status: @evento['status'], end_reason: @evento['reason'].presence, duration_seconds: duracao,
                 meta: (call.meta || {}).except(Waha::Ligacoes::Passagem::CHAVE).merge('ended_at' => Time.zone.now.to_i))
    marcar_conversa(call)
  end

  # Quantos segundos o cliente ficou na música, quando desligou em espera; senão nil. Nunca na ligação da agente de IA
  # (#3530): quem põe em espera é quem atendeu, e ela não tem atendente da equipe. O cartão "encerrada" e a linha dizem
  # o mesmo, mesmo que o motor mande onHold.
  def esperou(call)
    return unless @evento['onHold'] == true
    return if call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA]

    desde = call.meta.to_h[Waha::Ligacoes::Espera::CHAVE] || @evento['heldAt']
    desde ? [Time.zone.now.to_i - desde.to_i, 0].max : true
  end

  def avisar_fim(call)
    call.broadcast_voice_call_event('ended', status: call.display_status, end_reason: call.end_reason,
                                             duration_seconds: call.duration_seconds,
                                             accepted_by_agent_id: call.accepted_by_agent_id,
                                             accepted_by_agent_name: call.accepted_by_agent&.available_name,
                                             em_espera: !@esperou.nil?)
  end

  def de_saida
    call = registro
    return guardar_para_o_registro if call.nil?

    case @evento['status']
    when 'in_progress'
      Waha::Ligacoes::Saida.atendeu!(call, @evento)
      em_curso
    when *TERMINAIS then terminou
    end
  end

  # O motor respondeu ao Ligar e já avisou, antes de o painel gravar o registro. Guarda; se o registro foi gravado
  # entre a busca e a guarda, aplica já (o Ligar pode ter lido a lista antes de o aviso entrar).
  def guardar_para_o_registro
    Waha::Ligacoes::AvisosDeSaida.guardar(@inbox, @evento)
    Waha::Ligacoes::AvisosDeSaida.aplicar!(@inbox, call_id) if Call.waha.exists?(inbox_id: @inbox.id, provider_call_id: call_id)
    nil
  end

  def acrescentar_na_linha(call)
    return Waha::Ligacoes::LinhaDeSaida.terminou!(call, esperou: @esperou) if call.outgoing?
    return atendida_na_linha(call, call.accepted_by_agent&.available_name, em_espera: @esperou) if call.accepted_by_agent_id.present?

    # A agente de IA atendeu (#3530) e o cliente desligou. Sem espera: quem põe em espera é quem atendeu
    # (Espera#conferir_dono!), e a ligação da IA não tem atendente da equipe.
    agente_ia = Waha::Ligacoes::Ia::Atendimento.nome_na_linha(call)
    return atendida_na_linha(call, agente_ia, em_espera: nil) if agente_ia
    return Waha::Ligacoes::LinhaDaConversa.atualizar!(@inbox, call_id, 'answered', 'no_celular' => true) if call.end_reason == 'accepted_elsewhere'

    # Na caixa WAHA comum, o conector escreve "perdida" ou "recusada"; o Híbrido não tem conector (#3748).
    Waha::Ligacoes::LinhaDoHibrido.terminou!(@inbox, call_id, call.end_reason) if hibrida?
  end

  # A linha desta ligação. Sem ela: :espera (o conector ainda vai entregá-la) ou nil. #3748: na caixa oficial com o
  # Híbrido, ninguém mais cria a linha, e o painel a cria no toque com o contato e a conversa da caixa oficial; sem o
  # telefone de quem liga, nil, e a ligação toca só no celular.
  def linha_da_ligacao
    linha = Waha::Ligacoes::LinhaDaConversa.achar(@inbox, call_id)
    return linha if linha
    return :espera unless hibrida?

    Waha::Ligacoes::LinhaDoHibrido.criar!(@inbox, call_id, @evento['from'])
  end

  def hibrida?
    Waha::Ligacoes::Caixa.hibrida?(@inbox)
  end

  def atendida_na_linha(call, agente, em_espera:)
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@inbox, call_id, 'ended',
                                               'agente' => agente, 'duracao' => call.duration_seconds,
                                               'caiu' => CAIU.include?(call.end_reason) || nil, 'em_espera' => em_espera)
  end

  def registrar_gravacao
    estado = GRAVACAO[@evento['recording']]
    call = registro
    return if estado.nil? || call.nil? || Waha::Ligacoes::Gravacao::GUARDADAS.include?(Waha::Ligacoes::Gravacao.estado(call))

    Waha::Ligacoes::Gravacao.marcar!(call, estado: estado)
  end

  # #3890: quem está ouvindo, como o motor diz (`listeners`). Na ligação encerrada, ninguém.
  def registrar_ouvintes
    call = registro
    return if call.nil? || !(@evento.key?('listeners') || call.terminal?)

    Waha::Ligacoes::Ouvintes.registrar!(call, @evento['listeners'], vez: @evento['listenersSeq'])
  end

  def marcar_conversa(call)
    call.conversation.mesclar_atributos!('call_status' => call.display_status, 'call_direction' => call.direction_label)
  end

  def registro
    @registro ||= Call.waha.find_by(inbox_id: @inbox.id, provider_call_id: call_id)
  end

  def chave_do_fim
    "waha:ligacao:fim:#{@inbox.id}:#{call_id}"
  end

  def marcar_fim_antes_do_toque
    ::Redis::Alfred.setex(chave_do_fim, 1, FIM_ANTES_DO_TOQUE_TTL)
  end

  def terminou_antes?
    ::Redis::Alfred.get(chave_do_fim).present?
  end
end
