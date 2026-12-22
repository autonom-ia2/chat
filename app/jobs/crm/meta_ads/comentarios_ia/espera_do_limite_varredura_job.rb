# IA cuida dos comentários (#4010), de 5 em 5 minutos: recomeça a fila das caixas que pararam no limite por hora da Meta e a de um
# processo que morreu no meio, devolve ao rodízio os posts que voltaram (EsperaDoLimite) e refaz a fila que o Redis perdeu
# (RefazerAFila). Com uma caixa, só ela: é o minuto que virou.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(inbox_id = nil)
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    return espera.chamar(inbox_id) if inbox_id

    Crm::MetaAds::ComentariosIa::RefazerAFila.se_preciso!
    espera.caixas.each do |caixa|
      espera.acordar_parados!(caixa)
      espera.chamar(caixa)
    end
  end
end
