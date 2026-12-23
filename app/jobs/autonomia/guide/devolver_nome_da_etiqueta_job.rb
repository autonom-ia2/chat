# A etiqueta que o desfazer do Guia devolveu ao nome antigo (#4085): as conversas e os contatos que ficaram com o nome
# que o Guia tinha posto voltam junto, pelo mesmo serviço que os renomeou.
class Autonomia::Guide::DevolverNomeDaEtiquetaJob < ApplicationJob
  queue_as :default

  def perform(account_id, label_id, nome_do_guia)
    etiqueta = ::Label.find_by(id: label_id, account_id: account_id)
    # Sem a etiqueta não há nome para devolver; com outra usando aquele nome, as conversas podem ser dela.
    return if etiqueta.nil? || ::Label.exists?(account_id: account_id, title: nome_do_guia)

    ::Labels::UpdateService.new(new_label_title: etiqueta.title, old_label_title: nome_do_guia, account_id: account_id).perform
  end
end
