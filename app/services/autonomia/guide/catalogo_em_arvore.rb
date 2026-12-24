# A lista de leituras em árvore (#4082): o mesmo que a lista corrida, com o começo repetido escrito uma vez só.
#
#   contacts, contacts/:id, contacts/:id/notes, crm/pipelines
#   =>
#   contacts
#   contacts/(:id, :id/notes)
#   crm/pipelines
#
# Todo nome escrito é uma leitura. O que só existe como caminho (`crm`) nunca aparece sozinho: sai sempre com a barra.
module Autonomia::Guide::CatalogoEmArvore
  COMO_LER = 'Cada nome é uma leitura; `x/(a, b/c)` quer dizer `x/a` e `x/b/c`. Peça sempre pelo nome inteiro.'.freeze

  module_function

  # recursos: ['contacts', 'contacts/:id', ...] -> String, um começo por linha.
  def montar(recursos)
    galhos(recursos.map { |recurso| recurso.split('/') }).join("\n")
  end

  def galhos(caminhos)
    caminhos.group_by(&:first).flat_map { |nome, grupo| ramo(nome, grupo.map { |caminho| caminho.drop(1) }) }
  end

  # O nome sozinho, quando ele mesmo é uma leitura, e o nome com o que vem depois dele.
  def ramo(nome, restos)
    filhos = galhos(restos.reject(&:empty?))
    [*(nome if restos.any?(&:empty?)), *("#{nome}/#{juntos(filhos)}" if filhos.any?)]
  end

  def juntos(filhos) = filhos.one? ? filhos.first : "(#{filhos.join(', ')})"
end
