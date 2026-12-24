# Vender na conversa (#4010): o agente parou, ou saiu da caixa. Quem confere se o Direct ficou sem ninguém, e se ele vende, é o
# DirectParadoJob. Só para conta com a chave da venda: nas outras, nem o job.
module Crm::AvisaDirectParado
  extend ActiveSupport::Concern

  private

  def avisar_direct_parado(inbox_ids)
    return unless account&.feature_enabled?(Crm::MetaAds::ComentariosIa::Venda::FLAG)

    Crm::MetaAds::ComentariosIa::Venda::DirectParadoJob.depois_de_sair(inbox_ids)
  end
end
