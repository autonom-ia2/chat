# Os itens de uma tarefa longa que o Guia não sabe se terminou (#4083), numa linha só do relatório: o nome de todos e o
# botão que leva a cada um dos primeiros. Não são falha: a pessoa olha e, se não foi feito, pede de novo.
class Autonomia::Guide::Tarefas::AConferir
  Item = ::Autonomia::Guide::TarefaItem
  MAX_BOTOES = 5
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
    e = traduzir('e')
    nomes = @itens.map(&:erro).to_sentence(words_connector: ', ', two_words_connector: e, last_word_connector: e)
    traduzir('sem_confirmar', count: @itens.size, nomes: nomes, ver: (traduzir('ver') if telas.any?))
  end

  def telas
    @telas ||= begin
      acao = ::Autonomia::Guide::Tarefas::Receita.new(@tarefa.receita).acao
      tela = ::Autonomia::Guide::TelaDoCliente.new(account: @tarefa.account, user: @tarefa.user)
      @itens.first(MAX_BOTOES).flat_map { |item| tela.todas(acao, alvo(item)) }.uniq
    end
  end

  def alvo(item)
    campo = CLIENTES[item.record_type]
    campo ? { campo => [item.record_id.to_s] } : {}
  end

  def traduzir(chave, **opcoes) = I18n.t("autonomia.guide.tarefa.#{chave}", **opcoes)
end
