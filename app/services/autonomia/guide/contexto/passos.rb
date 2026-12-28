# O que o Guia FAZ na conta durante um pedido, passo a passo (extraído de `Contexto`, que passou do teto de tamanho).
#
# #4083 — cada passo é anotado antes e depois de rodar: o pedido que caiu no meio segue de onde parou, e o que não se sabe se
# chegou ao cliente não se repete (`AndamentoAnterior`).
module Autonomia::Guide::Contexto::Passos
  # #4083 — o que este pedido já tinha feito quando o processo caiu, para o modelo seguir de onde parou. '' no pedido novo.
  def bloco_da_retomada = @andamento_anterior.bloco

  # Executa agora, anotando cada linha que mudar para desfazer (#855). Uma
  # execução por turno, com quantos passos o pedido precisar: criar a função,
  # aplicá-la a três agentes e ajustar a caixa cabem no mesmo turno.
  def executar(acao, dados)
    ::Autonomia::Guide::Retomada.conferir_vez!
    acoes.conferir!(acao, dados)
    marca = ::Autonomia::Guide::AndamentoAnterior.marca(acao, dados)
    alvo = ::Autonomia::Guide::AlvoDoPasso.de(acao, dados)
    @andamento_anterior.ja_feito(acao, marca, alvo) || fazer(acao, dados, marca: marca, alvo: alvo)
  end

  private

  def fazer(acao, dados, marca:, alvo:)
    passo = nil
    com_volta = acoes.desfazivel?(acao)
    resultado, respondidos = ::Autonomia::Guide::CartoesAbertos.new(turno_de_agora, acao: acao, dados: dados, lembrados: @tocados).respondidos do
      @execucao ||= abrir_execucao
      passo = @execucao.comecar_passo(acao: acao, frase: dados[:descricao], marca: marca, caminho: dados[:caminho], alvo: alvo,
                                       sem_volta: !com_volta)
      gravar(passo, alvo, com_volta: com_volta) { acoes.executar(acao, dados) }
    end
    @cartoes_respondidos |= respondidos
    (na_duvida?(resultado, alvo) ? pelo_dado(passo) : resultado).tap do
      ::Autonomia::Guide::CartaoDaCampanha::DoPasso.anotar(@execucao, passo, acao, dados)
      ao_vivo&.feitos(frases_do_feito)
    end
  end

  # O que já deu certo neste pedido, nas palavras do próprio Guia.
  def frases_do_feito = (@execucao&.passos || []).select { |passo| passo['ok'] }.pluck('frase').compact_blank

  def turno_de_agora = @turno_de_agora ||= (::Autonomia::Guide::Turno.find_by(id: @turno_id) if @turno_id)

  # O desfecho do passo e o que dá para desfazer dele são gravados juntos. O que ficou na dúvida não ganha desfecho.
  def gravar(passo, alvo, com_volta:, &)
    concluir = ->(feito) { @execucao.terminar_passo(passo, feito: feito.ok, registro: feito.registro) unless na_duvida?(feito, alvo) }
    ::Autonomia::Guide::Diario.gravando(@execucao, passo, ao_persistir: concluir, com_volta: com_volta, &)
  rescue ActiveRecord::ActiveRecordError
    # A ação rodou, e a anotação dela falhou.
    raise if alvo.nil?

    # O desfecho que a transação derrubada levou ainda está na memória.
    @execucao.reload
    pelo_dado(passo)
  end

  # Ninguém anotou o fim: o registro gravado diz que foi feito. Sem ele, fica a dúvida.
  def pelo_dado(passo)
    ::Autonomia::Guide::RegistroDoPasso.fechar!(@execucao)
    feito = @execucao.passos[passo]
    feito['ok'] ? ::Autonomia::Guide::AndamentoAnterior.resultado(feito) : @andamento_anterior.na_duvida!(feito)
  end

  # A plataforma falhou no meio, e a ação alcança um cliente.
  def na_duvida?(feito, alvo) = feito.incerto && alvo.present?

  # O pedido retomado segue na mesma execução (um desfazer só para tudo) e com os mesmos cartões na tela.
  def continuar
    @execucao = @andamento_anterior.execucao
    @tarefa = @andamento_anterior.tarefa
    @revisao = @andamento_anterior.revisao
    @andamento_anterior.registros.each { |registro| lido({ id: registro }.to_json) }
  end

  # Ligada ao turno já na abertura: se o processo cair depois, a tela e a retomada ainda sabem o que foi feito (#4083).
  def abrir_execucao
    ::Autonomia::Guide::Execucao.abrir(account: @account, user: @user).tap { |execucao| marcar_no_turno(execution_id: execucao.id) }
  end

  # Com o acesso de quem pediu: se o turno cair, quem perder o acesso não ouve de novo o que ele fez ou planejou.
  def marcar_no_turno(na_conversa: nil, **dados)
    turno = ::Autonomia::Guide::Turno.find_by(id: @turno_id) if @turno_id
    return if turno.nil?

    acesso = ::Autonomia::Guide::AcessoDoTurno.new(@account_user).marca
    turno.update!(**dados, diagnostico: turno.diagnostico.to_h.merge(::Autonomia::Guide::AcessoDoTurno::CHAVE => acesso)
                                             .merge(::Autonomia::Guide::NaConversa.para_guardar(na_conversa).to_h))
  end
end
