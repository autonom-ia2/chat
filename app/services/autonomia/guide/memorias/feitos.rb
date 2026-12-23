# O que o Guia já fez para esta pessoa, em qualquer conversa, com o desfecho (#4082): sem isto ele esquecia, na pergunta
# seguinte, o que tinha acabado de fazer, o que ela confirmou no cartão e o que falhou.
#
# Sai do estado real, e não da conversa: o turno que caiu depois de agir e o que ela desfez pelo painel entram certos.
class Autonomia::Guide::Memorias::Feitos
  # O prazo em que dá para desfazer, o mesmo da `Execucao`.
  JANELA = ::Autonomia::Guide::Execucao::PRAZO
  MAX_ITENS = 8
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
    @itens ||= (passos + confirmados + tarefas).sort_by(&:quando).last(MAX_ITENS).reverse.map do |feito|
      "#{@linha.montar(feito.quando, feito.texto, MAX_ITEM)} (#{feito.desfecho})"
    end
  end

  # Os lotes de uma tarefa longa ficam de fora: a tarefa inteira é um item só.
  def passos
    execucoes = ::Autonomia::Guide::Execucao.de(@account, @user).where(task_id: nil, created_at: JANELA.ago..)
                                            .order(id: :desc).limit(MAX_ITENS)
    execucoes.flat_map do |execucao|
      execucao.passos.last(MAX_ITENS).map { |passo| Feito.new(execucao.created_at, passo['frase'], desfecho(execucao, passo)) }
    end
  end

  def desfecho(execucao, passo)
    return 'não deu certo' unless passo['ok']

    execucao.desfeita? ? 'feito, e depois desfeito' : 'feito'
  end

  # As ações sem desfazer, que só rodam quando a pessoa confirma no cartão.
  def confirmados
    turnos = ::Autonomia::Guide::Turno.de(@account, @user).where(created_at: JANELA.ago..).where.not(acao_estado: nil)
    turnos.order(created_at: :desc).limit(MAX_ITENS).map do |turno|
      feita = turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_FEITA
      Feito.new(turno.updated_at, turno.acao.to_h['descricao'],
                feita ? 'a pessoa confirmou no cartão, e foi feito' : 'a pessoa confirmou no cartão, e não deu certo')
    end
  end

  TAREFA = {
    ::Autonomia::Guide::Tarefa::CONCLUIDA => 'tarefa concluída', ::Autonomia::Guide::Tarefa::CANCELADA => 'tarefa cancelada',
    ::Autonomia::Guide::Tarefa::FALHOU => 'a tarefa parou com erro', ::Autonomia::Guide::Tarefa::DESFEITA => 'tarefa desfeita'
  }.freeze

  def tarefas
    ::Autonomia::Guide::Tarefa.de(@account, @user).where(status: TAREFA.keys, updated_at: JANELA.ago..)
                              .order(updated_at: :desc).limit(MAX_ITENS).map do |tarefa|
      Feito.new(tarefa.updated_at, tarefa.descricao, "#{TAREFA[tarefa.status]}: #{tarefa.feitos} de #{tarefa.total} feitos")
    end
  end
end
