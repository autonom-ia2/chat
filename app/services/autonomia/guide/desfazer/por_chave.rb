# A coluna que guarda várias escolhas sem relação entre si (`accounts.settings`: ritmo de envio, resolução automática,
# tradução). No desfazer do Guia cada chave conta sozinha: a escolha que outra pessoa mudou depois fica, e não impede as
# do Guia de voltar (#4085).
class Autonomia::Guide::Desfazer::PorChave
  COLUNAS = { 'accounts' => %w[settings] }.freeze

  def self.vale?(tabela, coluna) = COLUNAS.fetch(tabela, []).include?(coluna)

  def initialize(antes, depois, atual)
    @antes = antes.to_h
    @depois = depois.to_h
    @atual = atual.to_h
  end

  def mexido?
    chaves.any? { |chave| @atual[chave] != @depois[chave] }
  end

  def valor
    @atual.except(*chaves).merge(@antes.slice(*chaves))
  end

  private

  def chaves
    @chaves ||= (@antes.keys | @depois.keys).reject { |chave| @antes[chave] == @depois[chave] }
  end
end
