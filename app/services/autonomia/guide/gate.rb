# O gate de uma explicação do manual, como o gerador escreve a partir da rota:
#   feature flag `inbox_management`; papel `administrator` ou `inbox_view`
module Autonomia::Guide::Gate
  RECURSO = 'feature flag '.freeze
  PAPEL = 'papel '.freeze

  module_function

  # Os recursos da conta que abrem a tela. Lista vazia: ela não depende de nenhum.
  def recursos(gate) = valores(gate, RECURSO)

  # Os papéis e chaves de função que abrem a tela. Lista vazia: ela não restringe perfil.
  def papeis(gate) = valores(gate, PAPEL)

  def valores(gate, marca)
    trecho = gate.to_s.split(';').map(&:strip).find { |parte| parte.start_with?(marca) }
    return [] if trecho.nil?

    trecho.delete_prefix(marca).split(' ou ').map { |valor| valor.delete('`').strip }.reject(&:empty?)
  end
end
