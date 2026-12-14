# Baixa a foto do perfil do WhatsApp para o contato (#3677) e só então registra qual foto é (Whatsapp::PerfilDoContato):
# download que falhou ou que o Avatar::AvatarFromUrlJob pulou (limite de 1 minuto) não fica marcado como feito, e a
# próxima busca tenta de novo.
class Whatsapp::FotoDoPerfilJob < ApplicationJob
  queue_as :purgable

  def perform(contact, url)
    antes = contact.avatar.attachment&.id
    Avatar::AvatarFromUrlJob.perform_now(contact, url)
    contact.reload
    if contact.avatar.attached? && contact.avatar.attachment.id != antes
      Whatsapp::PerfilDoContato.registrar_foto(contact, url)
    else
      Whatsapp::PerfilDoContato.esquecer_tentativa(contact)
    end
  end
end
