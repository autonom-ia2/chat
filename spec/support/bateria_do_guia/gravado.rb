# Em que campo o Guia gravou, lido do caderno dele (`Autonomia::Guide::Mudanca`), e não do que ele disse. Sem isto, "salvei
# o CPF" com o campo da ficha vazio não deixava ver onde o dado foi parar (M03, 23/12/2026).
#
# Só nomes ("contacts.custom_attributes.cpf"), nunca o valor: o placar fica num artefato público.
module BateriaDoGuia::Gravado
  module_function

  # Sem repetir, na ordem em que foram gravados. Criar e apagar mexem na linha inteira: vai só a tabela.
  def campos(mudancas)
    mudancas.flat_map do |mudanca|
      next ["#{mudanca.tabela} (#{mudanca.operacao})"] unless mudanca.operacao == 'update'

      chaves(mudanca.antes, mudanca.depois).map { |chave| "#{mudanca.tabela}.#{chave}" }
    end.uniq
  end

  # As chaves que mudaram, entrando nas colunas JSON.
  def chaves(antes, depois)
    mudaram = (antes.keys | depois.keys).without('updated_at').reject { |chave| antes[chave] == depois[chave] }
    mudaram.flat_map do |chave|
      dentro = [antes[chave], depois[chave]].map { |valor| valor.is_a?(Hash) ? valor : {} }
      chaves(*dentro).map { |nome| "#{chave}.#{nome}" }.presence || [chave]
    end
  end
end
