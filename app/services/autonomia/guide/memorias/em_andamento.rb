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

  # Onde está o cartão que ela ainda não confirmou. O de outra conversa não aparece na tela de agora: sem dizer isso, o Guia
  # o dava por pronto e não propunha de novo, e a pessoa ficava sem cartão nenhum (#4085).
  CARTAO = {
    a_vista: 'está à vista nesta conversa',
    na_fila: 'aparece nesta conversa depois que ela responder ao cartão da frente',
    de_outra: 'ficou em OUTRA conversa e não aparece nesta tela'
  }.freeze
  DE_OUTRA = 'O cartão que ficou em outra conversa não serve aqui. Se ela pedir isso de novo, proponha de novo com `propor_acao`, ' \
             'e só diga que há um cartão pronto depois de propor nesta resposta.'.freeze

  # `turno_id`: o turno da pergunta de agora, para saber em que conversa ela está. Sem ele, todo cartão é de outra.
  def initialize(account:, user:, turno_id: nil)
    @account = account
    @user = user
    @turno_id = turno_id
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
    com_teto(abertas) do |tarefa|
      "#{@linha.montar(tarefa.created_at, tarefa.descricao, MAX_ITEM)} " \
        "(tarefa id=#{tarefa.id}, #{TAREFA[tarefa.status]}: #{tarefa.feitos} de #{tarefa.total} feitos)"
    end
  end

  def com_teto(abertos, &)
    faltam = abertos.size - MAX_ITENS
    linhas = abertos.first(MAX_ITENS).map(&)
    faltam.positive? ? linhas + ["- e mais #{faltam}"] : linhas
  end

  def escondido?(turno)
    return false if turno.nil?

    @acesso ||= ::Autonomia::Guide::AcessoDoTurno.de(@account, @user)
    @acesso.esconde?(turno)
  end

  # Só os cartões da última pergunta com proposta, a desta conversa e a da pessoa: a proposta nova é a que vale. Com várias
  # (`FilaDeAcoes`), as que ela ainda não respondeu, na ordem.
  def cartoes
    abertos = propostos.select { |turno| espera_o_toque?(turno) && !escondido?(turno) }
    linhas = com_teto(abertos) do |turno|
      "#{@linha.montar(turno.created_at, @linha.frase_da_acao(turno), MAX_ITEM)} " \
        "(você propôs no cartão, e ela ainda não confirmou: não foi feito; #{CARTAO[onde_esta(turno)]})"
    end
    abertos.any? { |turno| de_outra?(turno) } ? linhas + [DE_OUTRA] : linhas
  end

  # A que chegou parada, porque a antiga já foi (`TrocaNaFila`), não pergunta nada.
  def espera_o_toque?(turno) = turno.acao_estado.nil? && !turno.acao[::Autonomia::Guide::TrocaNaFila::JA_FOI]

  def onde_esta(turno)
    return :de_outra if de_outra?(turno)

    fila.espera_a_vez?(turno) ? :na_fila : :a_vista
  end

  def de_outra?(turno) = turno.conversation_id != conversa_de_agora

  def conversa_de_agora
    @conversa_de_agora ||= ::Autonomia::Guide::Turno.de(@account, @user).where(id: @turno_id).pick(:conversation_id) if @turno_id
  end

  # Como na tela (`Conversa#na_vez`): o que ela não vê mais não segura a vez de ninguém.
  def fila = @fila ||= ::Autonomia::Guide::FilaDeAcoes.new(propostos.reject { |turno| escondido?(turno) })

  # As desta conversa vêm na frente: a proposta mais nova pode ter nascido em outra, e o cartão à vista continua valendo.
  def propostos
    @propostos ||= begin
      turnos = ::Autonomia::Guide::Turno.de(@account, @user).where(created_at: CARTAO_VALE.ago..).where.not(acao: nil)
      [turnos.where(conversation_id: conversa_de_agora), turnos].flat_map { |onde| da_ultima_pergunta(onde) }.uniq
    end
  end

  def da_ultima_pergunta(turnos)
    ultimo = turnos.order(created_at: :desc, id: :desc).first
    ultimo ? turnos.da_mesma_pergunta(ultimo).order(:created_at, :id).to_a : []
  end
end
