# A foto da Meta (#4009) só para quem ainda não tem: o job espera numa fila baixa, e nesse tempo a equipe pode ter posto a dela.
class Instagram::FotoDaPessoaJob < Avatar::AvatarFromUrlJob
  def perform(contact, url)
    super unless contact.avatar.attached?
  end
end
