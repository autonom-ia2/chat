# A ação sem desfazer que a pessoa confirmou na tela (#4083): executa uma vez só e nunca diz "não consegui" sem saber.
#
# O turno guarda o desfecho (#861) e, desde agora, também o começo. Se o servidor cai entre a mensagem sair e o desfecho
# ser anotado, o turno fica em `comecou`: a mesma chamada, que a tela repete sozinha com o mesmo `pedido_id`, não executa
# de novo. Ela confere pelo dado (`ConferenciaDaAcao`) e responde feita, não feita ou sem certeza.
#
# A trava impede que dois cliques ao mesmo tempo passem.
class Autonomia::Guide::AcaoConfirmada
  # `tela`: onde a pessoa vê se foi feito, quando nem o dado responde.
  Desfecho = Struct.new(:estado, :mensagem, :tela, :na_hora, keyword_init: true)

  # O que só a tela lê; no turno ficam `comecou`, `feita` e `falhou`.
  EXECUTANDO = 'executando'.freeze
  NAO_FEITA = 'nao_feita'.freeze
  SEM_CERTEZA = 'sem_certeza'.freeze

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
    @repeticao = repeticao
  end

  def perform
    return sem_turno if turno.nil?
    return guardado if feita?

    desfecho = nil
    travou = Redis::LockManager.new.with_lock("autonomia:guide:acao:#{turno.id}", TEMPO_DA_TRAVA) { desfecho = na_trava }
    travou ? desfecho : Desfecho.new(estado: EXECUTANDO, mensagem: traduzir('in_progress'))
  end

  private

  def turno
    return if @pedido_id.nil?

    @turno ||= ::Autonomia::Guide::Turno.de(@account, @user).find_by(pedido_id: @pedido_id)
  end

  # Sem o turno não há onde saber se já foi feito: só o toque da pessoa executa, a repetição da tela não.
  def sem_turno = @repeticao ? sem_certeza : executar

  def na_trava
    turno.reload
    return guardado if feita?
    return conferir if turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_COMECOU
    # A recusa já foi dada e só a resposta se perdeu. Um toque novo da pessoa tenta de novo.
    return guardado if @repeticao && turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_FALHOU
    # O "Sim" não chegou aqui e, em outra aba, a pessoa disse "Não": a repetição da tela não executa o que ela recusou.
    return nao_feita if @repeticao && turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_CANCELADA

    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_COMECOU, acao_resultado: nil,
                  diagnostico: turno.diagnostico.to_h.merge(::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM => Time.current.iso8601(6)))
    executar
  end

  def executar
    resultado = ::Autonomia::Guide::Acoes.new(account: @account, user: @user, account_user: @account_user).executar(@acao, @dados)
    registrar(resultado)
    return conferir if resultado.incerto

    anotar(resultado.ok ? ::Autonomia::Guide::Turno::ACAO_FEITA : ::Autonomia::Guide::Turno::ACAO_FALHOU, resultado.mensagem)
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    anotar(::Autonomia::Guide::Turno::ACAO_FALHOU, e.message)
  end

  def conferir
    case conferencia.estado
    when ::Autonomia::Guide::Turno::ACAO_FEITA then anotar(::Autonomia::Guide::Turno::ACAO_FEITA, traduzir('done'))
    when NAO_FEITA
      # O turno volta a esperar o toque: os botões da proposta valem de novo.
      turno.update!(acao_estado: nil, acao_resultado: nil)
      nao_feita
    else sem_certeza
    end
  end

  def nao_feita = Desfecho.new(estado: NAO_FEITA, mensagem: traduzir('not_done_yet'))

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
