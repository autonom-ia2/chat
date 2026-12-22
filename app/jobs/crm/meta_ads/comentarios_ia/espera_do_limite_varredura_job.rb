# IA cuida dos comentários (#4010), de 5 em 5 minutos: recomeça a fila das caixas que pararam no limite por hora da Meta e a de um
# processo que morreu no meio, tira quem passou dos 7 dias (EsperaDoLimite) e pede para refazer a fila que o Redis perdeu
# (RefazerAFila), em outro job, que não segura as caixas. Com uma caixa, só ela: é o minuto que virou.
class Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(inbox_id = nil)
    @espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    return @espera.chamar(inbox_id) if inbox_id

    Crm::MetaAds::ComentariosIa::RefazerAFilaJob.perform_later if Crm::MetaAds::ComentariosIa::RefazerAFila.precisa?
    # Quem ainda pode receber vem antes de quem já venceu.
    @espera.caixas.each { |caixa| @espera.chamar(caixa) }.each { |caixa| resolver_vencidos(caixa) }
  end

  private

  # Aqui mesmo, sem um job por pessoa: uma leva por caixa de cada vez, e o resto na próxima varredura. A tela já mostra todos como
  # vencidos desde a hora em que os 7 dias passam.
  def resolver_vencidos(inbox_id)
    Redis::LockManager.new.with_lock(@espera.chave('VENCIDOS', inbox_id), @espera::PRAZO_DO_ENVIO) do
      @espera.tirar_vencidos!(inbox_id).each { |comment_id| Crm::MetaAds::ComentariosIa::VezNaFila.new(inbox_id, comment_id).call }
    end
  end
end
