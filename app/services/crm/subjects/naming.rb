# Um card "tem assunto" quando alguém (pessoa ou IA) deu nome ao pedido. O card criado sozinho pela caixa nasce com o
# nome do contato, o telefone ou "Conversa #N" (Crm::Cards::Creator#derived_title): esse ainda não tem assunto.
# Comparação exata de texto com o que a plataforma pôs, não interpretação do que o cliente escreveu.
# O nome automático do contato pode ter sido trocado depois que o card nasceu com ele (#3330): o telefone formatado e o
# código interno do WhatsApp continuam sem ser assunto.
module Crm::Subjects::Naming
  def self.named?(card)
    return true if card.metadata.to_h['subject'].present?

    title = card.title.to_s.strip
    title.present? && !automatic_name?(card, title) && provisional_titles(card).none? { |provisional| provisional.casecmp?(title) }
  end

  def self.automatic_name?(card, title)
    card.contact.present? && Waha::NomeAutomatico.automatico?(title, card.contact)
  end

  def self.provisional_titles(card)
    contact = card.contact
    titles = [contact&.name, contact&.phone_number, contact&.email].map { |value| value.to_s.strip }
    titles << "Conversa ##{card.primary_conversation.display_id}" if card.primary_conversation
    titles.compact_blank
  end

  # provisorio (#2163): o nome é genérico e pode ser refinado uma vez (Crm::Subjects::NomeProvisorio).
  def self.metadata(card, source, titulo: nil, provisorio: false)
    (card.metadata || {}).merge('subject' => Crm::Subjects::NomeProvisorio.subject(source, titulo: titulo, provisorio: provisorio))
  end
end
