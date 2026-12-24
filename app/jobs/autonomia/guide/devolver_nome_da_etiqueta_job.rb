# As etiquetas que o desfazer do Guia devolveu ao nome antigo (#4085): as conversas e os contatos que ficaram com o nome
# que o Guia tinha posto voltam junto, pelo mesmo serviço que os renomeou.
#
# `trocas`: [id da etiqueta, nome a tirar, nome a pôr], na ordem em que o desfazer andou. É essa ordem que devolve duas
# etiquetas que trocaram de nome entre si. A segunda passada só pega sobra: nome que hoje é de alguma etiqueta fica.
class Autonomia::Guide::DevolverNomeDaEtiquetaJob < ApplicationJob
  queue_as :default

  def perform(account_id, trocas, segunda: false)
    da_conta = ::Label.where(account_id: account_id)
    titulos = da_conta.where(id: trocas.map(&:first)).pluck(:id, :title).to_h
    ate_o_nome_de_agora(trocas, titulos).each do |tirar, por|
      # Com outra etiqueta usando aquele nome, as conversas podem ser dela.
      donas = da_conta.where(title: tirar)
      donas = donas.where.not(id: titulos.keys) unless segunda
      next if donas.exists?

      ::Labels::UpdateService.new(new_label_title: por, old_label_title: tirar, account_id: account_id).perform
    end
  end

  private

  # A última troca de cada etiqueta vai direto ao nome que ela tem agora: alguém pode tê-la renomeado depois do desfazer,
  # e até criado outra com o nome antigo. A etiqueta que não existe mais fica de fora.
  def ate_o_nome_de_agora(trocas, titulos)
    trocas = trocas.select { |id, *| titulos.key?(id) }
    ultimas = trocas.each_with_index.to_h { |(id, *), indice| [id, indice] }
    esperam = []
    passos = trocas.each_with_index.map do |(id, tirar, por), indice|
      next [tirar, por] unless ultimas[id] == indice
      next [tirar, titulos[id]] unless ainda_sai?(trocas, indice, titulos[id])

      esperam << [passagem(id), titulos[id]]
      [tirar, passagem(id)]
    end
    passos + esperam
  end

  # O nome de agora é um que outra etiqueta do mesmo pedido ainda vai largar: ir direto misturaria as conversas das duas.
  # Elas esperam num nome só delas e chegam depois.
  def ainda_sai?(trocas, indice, titulo) = trocas.drop(indice + 1).any? { |_id, tirar, _por| tirar == titulo }

  def passagem(id) = "guia-devolvendo-#{id}"
end
