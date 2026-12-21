# A foto da Meta (#4009) só para quem ainda não tem: a que a equipe pôs enquanto o job esperava na fila, ou enquanto o arquivo
# baixava, fica.
class Instagram::FotoDaPessoaJob < Avatar::AvatarFromUrlJob
  discard_on ActiveRecord::RecordNotFound # contato apagado ou mesclado durante o download

  def perform(contact, url)
    super unless contact.avatar.attached?
  end

  private

  def attach_avatar(contact, arquivo)
    contact.with_lock { super unless contact.avatar.attached? }
  end

  # Endereço já tentado e contato ainda sem foto: o download falhou, e esta leitura tenta de novo.
  def duplicate_url?(_atributos, _url) = false
end
