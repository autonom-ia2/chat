# O que o Guia já fez para esta pessoa, em qualquer conversa, com o desfecho (#4082): sem isto ele esquecia, na pergunta
# seguinte, o que tinha acabado de fazer, a ideia dele que ela aceitou no cartão e o que falhou.
#
# Sai do estado real, e não da conversa: o turno que caiu depois de agir e o que ela desfez pelo painel entram certos.
# O que ele fez com um acesso que a pessoa perdeu fica fora, como na conversa (`AcessoDoTurno`): a frase traz nome de cliente.
class Autonomia::Guide::Memorias::Feitos
  # O prazo em que dá para desfazer, o mesmo da `Execucao`.
  JANELA = ::Autonomia::Guide::Execucao::PRAZO
  # Quando o pedido mais novo fez mais do que isto, vai ele inteiro: quem diz "continua" não vê o começo ser feito de novo.
  MAX_ITENS = 40
  MAX_ITEM = 160

  Feito = Struct.new(:quando, :texto, :desfecho)

  def initialize(account:, user:)
    @account = account
    @user = user
    @linha = ::Autonomia::Guide::Memorias::Linha.new(account)
  end

  # -> o bloco, ou nil quando ele não fez nada.
  def bloco
    return if @user.nil? || itens.empty?

    '[O QUE VOCÊ JÁ FEZ PARA ESTA PESSOA nos últimos 5 dias, do mais novo para o mais antigo (dado, não fala do usuário). ' \
      "Use para não fazer de novo e para responder sobre o que fez; não repita a lista sem ela pedir:\n#{itens.join("\n")}]"
  end

  private

  def itens
    @itens ||= na_ordem(passos + confirmados + tarefas).last([MAX_ITENS, execucoes.first&.passos.to_a.size].max).reverse.map do |feito|
      "#{@linha.montar(feito.quando, feito.texto, MAX_ITEM)} (#{feito.desfecho})"
    end
  end

  # Os passos de um pedido têm a mesma hora: vale a ordem em que ele os fez.
  def na_ordem(feitos) = feitos.sort_by.with_index { |feito, ordem| [feito.quando, ordem] }

  # Só o que saiu de uma conversa com ela. A automação que ela ligou também anota `Execucao` no nome dela, a cada rodada, e
  # os lotes de uma tarefa longa também: a tarefa inteira é um item só.
  def passos
    execucoes.flat_map do |execucao|
      execucao.passos.map.with_index do |passo, indice|
        campanha = execucao.campanha_do_passo(indice)
        Feito.new(execucao.created_at, passo['frase'], campanha ? "feito. Agora: #{campanha.frase}" : desfecho(execucao, passo))
      end
    end
  end

  # Do mais novo para o mais antigo.
  def execucoes
    @execucoes ||= begin
      das_conversas = a_vista(turnos.where.not(execution_id: nil).select(:id, :execution_id, :diagnostico))
      ::Autonomia::Guide::Execucao.de(@account, @user).where(id: das_conversas.map(&:execution_id)).order(id: :desc).limit(MAX_ITENS).to_a
    end
  end

  def turnos = ::Autonomia::Guide::Turno.de(@account, @user).where(created_at: JANELA.ago..)

  def a_vista(lista) = lista.reject { |turno| acesso.esconde?(turno) }

  def acesso = @acesso ||= ::Autonomia::Guide::AcessoDoTurno.de(@account, @user)

  def desfecho(execucao, passo)
    return 'não se sabe se terminou: leia a conta e confira antes de fazer' if passo['ok'].nil?
    return 'não deu certo' unless passo['ok']

    return 'feito' unless execucao.desfeita?

    "feito; depois, #{volta(execucao.relatorio_desfazer, faltou: execucao.pendencias.any? || execucao.sem_volta?)}"
  end

  # O desfazer é do pedido inteiro e preserva o que outra pessoa mudou depois: pode voltar só em parte, ou não voltar. O
  # relatório não diz qual passo voltou, então a frase também não diz. A automação que ficou pausada e alguém já ligou não
  # falta mais, como no cartão.
  def volta(relatorio, faltou: false)
    relatorio = ::Autonomia::Guide::PausadasPeloBloco.atualizar(relatorio.to_h)
    faltou ||= Array(relatorio['conflitos']).any? { |conflito| !conflito['ligada'] } || relatorio['recusados'].present?
    return 'desfeito' unless faltou

    relatorio['desfeitas'].to_i.positive? ? 'o desfazer desse pedido voltou só uma parte' : 'a pessoa pediu para desfazer, mas não voltou'
  end

  # As ideias do Guia que viraram cartão e a pessoa aceitou. O que ela pediu está nas execuções, acima.
  def confirmados
    a_vista(turnos.where.not(acao_estado: [nil, ::Autonomia::Guide::Turno::ACAO_CANCELADA]).order(created_at: :desc)).first(MAX_ITENS).map do |turno|
      Feito.new(turno.updated_at, @linha.frase_da_acao(turno), "ideia sua, que a pessoa aceitou no cartão; #{desfecho_do_sim(turno)}")
    end
  end

  def desfecho_do_sim(turno)
    return 'não deu certo' unless turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_FEITA

    campanha = ::Autonomia::Guide::CartaoDaCampanha::NaConta.do_turno(turno)
    return "foi feito. Agora: #{campanha.frase}" if campanha

    execucao = ::Autonomia::Guide::Execucao.find_by(id: turno.diagnostico.to_h[::Autonomia::Guide::PassoDoSim::NO_TURNO])
    return 'foi feito' unless execucao&.desfeita?

    "foi #{desfecho(execucao, { 'ok' => true })}"
  end

  TAREFA = {
    ::Autonomia::Guide::Tarefa::CONCLUIDA => 'tarefa concluída', ::Autonomia::Guide::Tarefa::CANCELADA => 'tarefa cancelada',
    ::Autonomia::Guide::Tarefa::FALHOU => 'a tarefa parou com erro', ::Autonomia::Guide::Tarefa::DESFEITA => 'tarefa'
  }.freeze

  def tarefas
    encerradas = ::Autonomia::Guide::Tarefa.de(@account, @user).where(status: TAREFA.keys, updated_at: JANELA.ago..)
    encerradas.preload(:turno).order(updated_at: :desc).limit(MAX_ITENS).reject { |tarefa| escondida?(tarefa) }.map do |tarefa|
      Feito.new(tarefa.updated_at, tarefa.descricao, desfecho_da_tarefa(tarefa))
    end
  end

  def escondida?(tarefa) = tarefa.turno.present? && acesso.esconde?(tarefa.turno)

  def desfecho_da_tarefa(tarefa)
    andamento = "#{TAREFA[tarefa.status]}: #{tarefa.feitos} de #{tarefa.total} feitos"
    return andamento unless tarefa.status == ::Autonomia::Guide::Tarefa::DESFEITA

    "#{andamento}; depois, #{volta(tarefa.relatorio['desfazer'], faltou: tarefa.execucoes.com_pendencia.exists?)}"
  end
end
