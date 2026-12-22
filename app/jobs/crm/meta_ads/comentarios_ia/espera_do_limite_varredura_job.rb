# IA cuida dos comentários (#4010), de 5 em 5 minutos: recomeça a fila das caixas que pararam no limite por hora da Meta, e a de um
# processo que morreu no meio, e devolve à fila a gente dos cuidados que voltaram (EsperaDoLimite). Sem ninguém esperando, não faz nada.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    espera.caixas.each do |inbox_id|
      espera.acordar_parados!(inbox_id)
      espera.chamar(inbox_id)
    end
  end
end
