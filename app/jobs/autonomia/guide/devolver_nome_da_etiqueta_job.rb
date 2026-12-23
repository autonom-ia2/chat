# As etiquetas que o desfazer do Guia devolveu ao nome antigo (#4085): as conversas e os contatos que ficaram com o nome
# que o Guia tinha posto voltam junto, pelo mesmo serviço que os renomeou.
#
# `trocas`: [id da etiqueta, nome a tirar, nome a pôr], na ordem em que o desfazer andou. É essa ordem que devolve duas
# etiquetas que trocaram de nome entre si. A segunda passada só pega sobra: nome que hoje é de alguma etiqueta fica.
class Autonomia::Guide::DevolverNomeDaEtiquetaJob < ApplicationJob
  queue_as :default

  def perform(account_id, trocas, segunda: false)
    da_conta = ::Label.where(account_id: account_id)
    ids = da_conta.where(id: trocas.map(&:first)).pluck(:id)
    trocas.each do |id, tirar, por|
      next unless ids.include?(id)

      # Com outra etiqueta usando aquele nome, as conversas podem ser dela.
      donas = da_conta.where(title: tirar)
      donas = donas.where.not(id: ids) unless segunda
      next if donas.exists?

      ::Labels::UpdateService.new(new_label_title: por, old_label_title: tirar, account_id: account_id).perform
    end
  end
end
