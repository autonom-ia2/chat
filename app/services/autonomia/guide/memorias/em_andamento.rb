# O que ficou aberto entre o Guia e esta pessoa (#4082): a tarefa longa que ainda não terminou e a ação que espera o toque
# dela no cartão. O que nasceu com um acesso que a pessoa perdeu fica fora (`AcessoDoTurno`). A revisão de conversas
# que está lendo tem o aviso próprio (`Revisoes::Aviso`).
class Autonomia::Guide::Memorias::EmAndamento
  MAX_ITENS = 5
  MAX_ITEM = 160
  # O cartão mais velho que isto a pessoa já deixou para trás.
  CARTAO_VALE = 1.day

  TAREFA = {
    ::Autonomia::Guide::Tarefa::AMOSTRA_PRONTA => 'esperando a pessoa ver a amostra e tocar em começar',
    ::Autonomia::Guide::Tarefa::NA_FILA => 'andando', ::Autonomia::Guide::Tarefa::RODANDO => 'andando',
    ::Autonomia::Guide::Tarefa::CANARIO => 'parada depois do primeiro lote, esperando a pessoa conferir e tocar em seguir',
    ::Autonomia::Guide::Tarefa::PAUSADA => 'pausada', ::Autonomia::Guide::Tarefa::DESFAZENDO => 'sendo desfeita'
  }.freeze

  def initialize(account:, user:)
    @account = account
    @user = user
    @linha = ::Autonomia::Guide::Memorias::Linha.new(account)
  end

  # -> o bloco, ou nil sem nada aberto.
  def bloco
    return if @user.nil?

    linhas = cartoes + tarefas
    return if linhas.empty?

    "[EM ANDAMENTO COM ESTA PESSOA (dado, não fala do usuário):\n#{linhas.join("\n")}]"
  end

  private

  # Só as colunas da linha: a receita, a amostra e o relatório de uma tarefa são grandes.
  def tarefas
    abertas = ::Autonomia::Guide::Tarefa.de(@account, @user).where(status: TAREFA.keys)
                                        .select(:id, :status, :descricao, :feitos, :total, :created_at, :turno_id)
                                        .preload(:turno).order(id: :desc).reject { |tarefa| escondido?(tarefa.turno) }
    linhas = abertas.first(MAX_ITENS).map do |tarefa|
      "#{@linha.montar(tarefa.created_at, tarefa.descricao, MAX_ITEM)} " \
        "(tarefa id=#{tarefa.id}, #{TAREFA[tarefa.status]}: #{tarefa.feitos} de #{tarefa.total} feitos)"
    end
    faltam = abertas.size - linhas.size
    faltam.positive? ? linhas + ["- e mais #{faltam}"] : linhas
  end

  def escondido?(turno)
    return false if turno.nil?

    @acesso ||= ::Autonomia::Guide::AcessoDoTurno.de(@account, @user)
    @acesso.esconde?(turno)
  end

  # Só os cartões da última pergunta: a proposta nova é a que vale. Com várias (`FilaDeAcoes`), as que ela ainda não
  # respondeu, na ordem.
  def cartoes
    abertos = propostos.select { |turno| turno.acao_estado.nil? && !escondido?(turno) }
    abertos.reverse.map do |turno|
      "#{@linha.montar(turno.created_at, @linha.frase_da_acao(turno), MAX_ITEM)} (você propôs no cartão, e ela ainda não confirmou: não foi feito)"
    end
  end

  def propostos
    recentes = ::Autonomia::Guide::Turno.de(@account, @user).where(created_at: CARTAO_VALE.ago..).where.not(acao: nil)
                                        .order(created_at: :desc, id: :desc).limit(MAX_ITENS).to_a
    pergunta = recentes.first&.da_pergunta
    recentes.select { |turno| turno.da_pergunta == pergunta }
  end
end
