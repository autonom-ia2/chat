# A ação sem desfazer que a pessoa confirmou na tela (#4083): executa uma vez só e nunca diz "não consegui" sem saber.
#
# O turno guarda o desfecho (#861) e, desde agora, também o começo. Se o servidor cai entre a mensagem sair e o desfecho
# ser anotado, o turno fica em `comecou`: a mesma chamada, que a tela repete sozinha com o mesmo `pedido_id`, não executa
# de novo. Ela confere pelo dado (`ConferenciaDaAcao`) e responde feita, não feita ou sem certeza.
#
# A trava impede que dois cliques ao mesmo tempo passem.
class Autonomia::Guide::AcaoConfirmada
  # `tela`: onde a pessoa vê se foi feito, quando nem o dado responde, ou o que já foi, quando o cartão novo foi apagado.
  # `descricao`: o que o cartão passa a mostrar, quando a hora marcada passou.
  # `conversa_id`: onde está o cartão que vale, quando a ação voltou corrigida.
  Desfecho = Struct.new(:estado, :mensagem, :tela, :na_hora, :descricao, :conversa_id, keyword_init: true)

  # O que só a tela lê; no turno ficam `comecou`, `feita` e `falhou`.
  EXECUTANDO = 'executando'.freeze
  NAO_FEITA = 'nao_feita'.freeze
  SEM_CERTEZA = 'sem_certeza'.freeze
  # A pessoa tocou depois da hora que o cartão mostrou (#4085): nada foi feito, e ele pergunta de novo.
  HORA_PASSOU = 'hora_passou'.freeze
  # A ação voltou corrigida em outro cartão (`TrocaNaFila`) antes deste toque: nada foi feito, e a tela leva a ele.
  CORRIGIDA = 'corrigida'.freeze

  RECUSADAS = [::Autonomia::Guide::Turno::ACAO_FALHOU, ::Autonomia::Guide::Turno::ACAO_CANCELADA].freeze

  # Cobre a requisição inteira (o servidor a mata aos 15s) com folga. Se o
  # processo cair no meio, a trava expira sozinha.
  TEMPO_DA_TRAVA = 30.seconds

  # `repeticao`: a tela voltou sozinha, sem toque novo da pessoa.
  def initialize(account:, user:, account_user:, pedido:, repeticao: false)
    @account = account
    @user = user
    @account_user = account_user
    @acao = pedido[:acao]
    @dados = pedido[:dados]
    @pedido_id = pedido[:pedido_id].to_s.presence
    # O toque em "Mandar agora", no cartão que já disse que a hora passou.
    @agora = pedido[:agora] == true
    @repeticao = repeticao
  end

  def perform
    return sem_turno if turno.nil?

    desfecho = feita? ? guardado : com_a_trava { na_trava }
    return perform if mudou_de_turno?

    desfecho.descricao = turno.acao['descricao'] if hora.passou?
    desfecho
  end

  # O "Não" no cartão. Nunca executa: o "Sim" que já começou em outra aba não vira recusa, ele é conferido, e só o que não
  # foi feito fica recusado. -> nil quando a recusa vale; senão, no que a ação deu.
  def recusar
    return if turno&.acao.blank?

    @acao = turno.acao['nome']
    @dados = turno.acao['dados'].to_h.deep_symbolize_keys
    desfecho = feita? ? guardado : com_a_trava { turno.with_lock { guardar_o_nao } }
    mudou_de_turno? ? recusar : desfecho
  end

  private

  def com_a_trava
    desfecho = nil
    travou = Redis::LockManager.new.with_lock("autonomia:guide:acao:#{turno.id}", TEMPO_DA_TRAVA) { desfecho = yield }
    travou ? desfecho : em_curso
  end

  def em_curso = Desfecho.new(estado: EXECUTANDO, mensagem: traduzir('in_progress'))

  # Numa transação só: a conferência solta a ação antes de a recusa ser gravada, e a repetição de outra aba não pode pegá-la.
  def guardar_o_nao
    return guardado if feita?

    desfecho = conferir if comecou?
    return desfecho if desfecho && desfecho.estado != NAO_FEITA

    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA) if turno.acao_estado.nil?
    nil
  end

  def turno
    return if @pedido_id.nil?

    @turno ||= ::Autonomia::Guide::Turno.de(@account, @user).find_by(pedido_id: @pedido_id)&.onde_esta_a_acao
  end

  # A que esperava na fila passou para outro turno enquanto este toque pedia a trava: vale o de lá, com a trava dele.
  def mudou_de_turno?
    atual = turno.onde_esta_a_acao
    return false if atual == turno

    @turno = atual
    true
  end

  # Sem o turno não há onde saber se já foi feito: só o toque da pessoa executa, a repetição da tela não.
  def sem_turno = @repeticao ? sem_certeza : executar

  def na_trava
    turno.reload
    return guardado if feita?
    return conferir if comecou?

    # A proposta corrigida trava o mesmo turno (`TrocaNaFila`): ou este toque começa antes dela, ou não começa.
    parou = turno.with_lock { o_que_impede || comecar }
    return parou if parou

    turno.contar_aos_antigos
    executar
  end

  # -> o desfecho de quem não vai executar; nil quando a ação pode começar.
  def o_que_impede
    return corrigida if turno.corrigida?
    return guardado if turno.trocada?
    # A recusa já foi dada e só a resposta se perdeu, ou a pessoa disse "Não" em outra aba antes de o "Sim" chegar aqui: a
    # repetição da tela não executa. Um toque novo da pessoa tenta de novo.
    return guardado if @repeticao && RECUSADAS.include?(turno.acao_estado)

    perguntar_a_hora if hora.passou? && !@agora
  end

  def comecar
    if hora.passou?
      agora = Time.current.iso8601
      @dados = hora.dados_de_agora(@dados, agora)
      turno.acao = hora.como_agora(agora)
    end
    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_COMECOU, acao_resultado: nil,
                  diagnostico: turno.diagnostico.to_h.merge(::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM => Time.current.iso8601(6)))
    nil
  end

  # A hora que o cartão mostrou, lida do turno: o que a tela manda não muda isso.
  def hora = ::Autonomia::Guide::CartaoDaCampanha::HoraMarcada.new(turno.acao)

  # Fica no turno, à espera do toque: a conversa reaberta já mostra a pergunta nova, mesmo depois de um "Não".
  # Na que chegou parada, este toque já respondeu ao aviso (`TrocaNaFila::JA_FOI`): agora ela pergunta como as outras.
  def perguntar_a_hora
    turno.update!(acao: hora.com_a_pergunta.except(::Autonomia::Guide::TrocaNaFila::JA_FOI), acao_estado: nil, acao_resultado: nil)
    Desfecho.new(estado: HORA_PASSOU, mensagem: turno.acao.dig('descricao', 'conserto', 'falta'))
  end

  def executar
    resultado = ::Autonomia::Guide::Acoes.new(account: @account, user: @user, account_user: @account_user).executar(@acao, @dados)
    registrar(resultado)
    return conferir if resultado.incerto

    return anotar(::Autonomia::Guide::Turno::ACAO_FALHOU, resultado.mensagem) unless resultado.ok

    anotar(::Autonomia::Guide::Turno::ACAO_FEITA, a_caminho || resultado.mensagem)
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    anotar(::Autonomia::Guide::Turno::ACAO_FALHOU, e.message)
  end

  # Depois de "Mandar agora", quando a campanha começa a sair; nil se já saiu. Lido do turno: quem conclui pode ser outro processo.
  def a_caminho = (hora.feita(@account) if turno && hora.mandou_agora?)

  def conferir
    return anotar(::Autonomia::Guide::Turno::ACAO_FEITA, a_caminho || traduzir('done')) if turno && hora.gravada?(@account)

    case conferencia.estado
    when ::Autonomia::Guide::Turno::ACAO_FEITA then anotar(::Autonomia::Guide::Turno::ACAO_FEITA, traduzir('done'))
    when NAO_FEITA
      # O turno volta a esperar o toque: os botões da proposta valem de novo.
      turno.update!(acao_estado: nil, acao_resultado: nil)
      Desfecho.new(estado: NAO_FEITA, mensagem: traduzir('not_done_yet'))
    when EXECUTANDO then em_curso
    else sem_certeza
    end
  end

  def corrigida
    Desfecho.new(estado: CORRIGIDA, mensagem: traduzir('corrigida'), conversa_id: turno.conversa_do_novo, tela: turno.campanha_que_ficou&.tela)
  end

  def sem_certeza = Desfecho.new(estado: SEM_CERTEZA, mensagem: traduzir('not_sure'), tela: conferencia.tela)

  def conferencia
    @conferencia ||= ::Autonomia::Guide::ConferenciaDaAcao.new(
      account: @account, user: @user, acao: @acao, dados: @dados, turno: turno
    )
  end

  def anotar(estado, mensagem)
    turno&.update!(acao_estado: estado, acao_resultado: mensagem.to_s)
    Desfecho.new(estado: estado, mensagem: mensagem, na_hora: true)
  end

  def feita? = turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_FEITA

  def comecou? = turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_COMECOU

  def guardado = Desfecho.new(estado: turno.acao_estado, mensagem: turno.acao_resultado)

  # Quem pediu, o que mudou e quando — para uma ação feita pelo Guia nunca virar
  # mudança sem dono.
  def registrar(resultado)
    Rails.logger.info(
      "[autonomia][guide][acao] account=#{@account.id} user=#{@user.id} " \
      "acao=#{@acao} ok=#{resultado.ok} incerto=#{resultado.incerto == true} registro=#{resultado.registro}"
    )
  end

  def traduzir(chave) = I18n.t("autonomia.guide.#{chave}")
end
