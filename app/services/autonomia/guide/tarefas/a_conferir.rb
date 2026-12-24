# Os itens de uma tarefa longa que o Guia não sabe se terminou (#4083), numa linha só do relatório: os nomes e o botão que
# leva a cada um. Não são falha: a pessoa olha e, se não foi feito, pede de novo.
class Autonomia::Guide::Tarefas::AConferir
  Item = ::Autonomia::Guide::TarefaItem
  MAX_NOMES = 5
  MAX_BOTOES = 3
  # O recurso da leitura que montou a lista -> o cliente em que cada item toca, como em `AlvoDoPasso`.
  CLIENTES = { 'contacts' => 'contact_id', 'conversations' => 'conversation_id', 'crm/cards' => 'card_id' }.freeze

  def initialize(tarefa)
    @tarefa = tarefa
    @itens = tarefa.itens.where(status: Item::CONFERIR).order(:posicao).to_a
  end

  # -> a linha do relatório, ou nil.
  def linha
    { 'status' => Item::CONFERIR, 'motivo' => motivo, 'total' => @itens.size, 'telas' => telas } if @itens.any?
  end

  private

  # `erro` guarda o nome do registro.
  def motivo
    nomes = @itens.first(MAX_NOMES).map(&:erro)
    nomes << traduzir('mais', count: @itens.size - MAX_NOMES) if @itens.size > MAX_NOMES
    traduzir('sem_confirmar', count: @itens.size, nomes: nomes.join(', '))
  end

  def telas
    acao = ::Autonomia::Guide::Tarefas::Receita.new(@tarefa.receita).acao
    tela = ::Autonomia::Guide::TelaDoCliente.new(account: @tarefa.account, user: @tarefa.user)
    @itens.first(MAX_BOTOES).filter_map { |item| tela.de(acao, { CLIENTES[item.record_type] => [item.record_id.to_s] }.compact) }.uniq
  end

  def traduzir(chave, **opcoes) = I18n.t("autonomia.guide.tarefa.#{chave}", **opcoes)
end
