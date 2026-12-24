# As etiquetas que o desfazer do Guia devolveu ao nome antigo (#4085): as conversas e os contatos que ficaram com o nome
# que o Guia tinha posto voltam junto, pelo mesmo serviço que os renomeou.
#
# `trocas`: [id da etiqueta, nome a tirar, nome a pôr], na ordem em que o desfazer andou. É essa ordem que devolve duas
# etiquetas que trocaram de nome entre si. A segunda passada só pega sobra: nome que hoje é de alguma etiqueta fica.
class Autonomia::Guide::DevolverNomeDaEtiquetaJob < ApplicationJob
  queue_as :default

  def perform(account_id, trocas, segunda: false)
    @account_id = account_id
    titulos = etiquetas.where(id: trocas.map(&:first)).pluck(:id, :title).to_h
    trocas = trocas.select { |id,| titulos.key?(id) }
    trocas.each { |_id, tirar, por| trocar(tirar, por, menos: segunda ? [] : titulos.keys) }
    seguir_nome_de_agora(trocas, titulos)
  end

  private

  def etiquetas = ::Label.where(account_id: @account_id)

  # Com outra etiqueta usando aquele nome, as conversas podem ser dela.
  def trocar(tirar, por, menos: [])
    return if etiquetas.where(title: tirar).where.not(id: menos).exists?

    ::Labels::UpdateService.new(new_label_title: por, old_label_title: tirar, account_id: @account_id).perform
  end

  # Alguém renomeou a etiqueta entre o desfazer e este job: a troca dessa pessoa já passou e não achou as conversas, que
  # ainda estavam com o nome do Guia. Elas seguem para o nome que a etiqueta tem agora.
  def seguir_nome_de_agora(trocas, titulos)
    trocas.to_h { |id, _tirar, por| [id, por] }.each do |id, por|
      trocar(por, titulos[id]) if titulos[id] != por
    end
  end
end
