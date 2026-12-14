# O motor tocou a música padrão porque perdeu a própria da caixa (#3512, `music: "fallback"`): envia de novo.
class Waha::Ligacoes::MusicaJob < ApplicationJob
  queue_as :low

  def perform(inbox_id)
    inbox = Inbox.find_by(id: inbox_id)
    Waha::Ligacoes::Musica.new(inbox).reenviar! if inbox
  end
end
