# Cuidar dos comentários (#3306): o endereço do perfil da caixa, para o botão "Ver o perfil" do convite. O canal não guarda
# o @: ele é lido na Meta e fica guardado por um dia. Sem resposta, nil: o convite vai sem o botão.
module Crm::MetaAds::ComentariosIa::PerfilDoInstagram
  TTL = 1.day

  module_function

  def url(channel)
    username = Rails.cache.fetch("comentarios_ia:perfil_do_instagram:#{channel.id}", expires_in: TTL, skip_nil: true) do
      Instagram::CommentsClient.new(channel).username.data.to_h['username'].presence
    end
    username && "https://www.instagram.com/#{username}/"
  end
end
