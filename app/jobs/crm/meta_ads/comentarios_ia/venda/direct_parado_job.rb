# Vender na conversa (#4010): a atendente saiu ou parou numa caixa que vende. Espera um instante, porque trocar de atendente também tira
# a antiga antes de pôr a nova, e só avisa se o Direct ficou mesmo sem ninguém. Uma vez por parada: tirar do Direct também para a
# atendente, e as duas mudanças chegam aqui.
class Crm::MetaAds::ComentariosIa::Venda::DirectParadoJob < ApplicationJob
  queue_as :low

  ESPERA = 1.minute
  UMA_VEZ = 10.minutes

  def self.depois_de_sair(inbox_ids)
    quem_fez = Current.user&.id
    inbox_ids.each { |inbox_id| set(wait: ESPERA).perform_later(inbox_id, quem_fez) }
  end

  def perform(inbox_id, quem_fez = nil)
    inbox = Inbox.find_by(id: inbox_id)
    return unless inbox && Crm::MetaAds::ComentariosIa::Venda::Ativa.direct_parado?(inbox)
    return unless Rails.cache.write("comentarios_ia/venda/direct_parado/#{inbox.id}", true, unless_exist: true, expires_in: UMA_VEZ)

    Crm::MetaAds::ComentariosIa::Venda::Avisar.direct_parado(inbox, quem_fez: quem_fez)
  end
end
