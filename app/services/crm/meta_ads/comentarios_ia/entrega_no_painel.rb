# Cuidar dos comentários (#3306): como o privado chega, para o passo em que o dono escolhe e para a tela do cuidado ligado.
#
# - `follow_available`: o post ou anúncio aparece no Instagram, onde dá para convidar a seguir e conferir quem segue.
# - `delivery`: o escolhido; nil enquanto o dono não escolheu (antes de ligar, ou com o privado desligado), e a tela começa
#   pelo recomendado.
# - `invite_text`, `path_texts`, `button` e `file`: o que ele montou.
class Crm::MetaAds::ComentariosIa::EntregaNoPainel
  def initialize(care:, networks:)
    @care = care
    @networks = networks
  end

  def no_painel
    { follow_available: @networks.include?('instagram'), delivery: (@care.delivery if @care.persisted? && @care.no_privado?),
      invite_text: @care.invite_text.to_s, path_texts: @care.path_texts.to_h, button: @care.button.presence, file: arquivo }
  end

  # Em "só para quem segue": `path`, em que ponto do caminho as pessoas estão (Crm::MetaAdsCommentPath.numeros), e, no anúncio
  # das duas redes, `facebook`: quantas receberam direto no Messenger. enviadas: as conversas do privado que a pessoa vê.
  def resultados(enviadas)
    return {} unless @care.caminho_na?('instagram') && @networks.include?('instagram')

    caminho = { path: Crm::MetaAdsCommentPath.numeros(@care.id) }
    return caminho unless @networks.many?

    caminho.merge(facebook: enviadas.where("conversations.additional_attributes -> 'meta_ads_comment' ->> 'network' = 'facebook'").count)
  end

  private

  def arquivo
    return unless @care.file.attached?

    blob = @care.file.blob
    { name: blob.filename.to_s, type: blob.content_type, size: blob.byte_size, url: Rails.application.routes.url_helpers.rails_blob_url(blob) }
  end
end
