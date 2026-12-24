# A cópia da conversa que sai por e-mail para a ficha (#4147): quem escreve pelo site e fecha a página recebe a resposta também no e-mail
# da ficha dele (ConversationReplyMailer), e pode pedir a conversa inteira. Depois que a pessoa confirmou o CPF, a conversa tem o seguro
# dela, e o e-mail da ficha pode ser antigo ou de outra pessoa: a confirmação vale para a conversa, não para ele. A cópia só sai quando a
# ficha é mesmo a do segurado: tem seguro desse CPF, e de mais ninguém. Senão, a resposta fica só onde ele perguntou.
module Carteira::CopiaPorEmail
  # O canal de e-mail fica de fora: ali o e-mail é a própria conversa, e quem confere o endereço é Carteira::PessoaDoCanal.
  def self.pode?(conversation)
    return true if conversation.inbox.email?

    confirmado = Carteira::Confirmacao.find_by(contact_inbox_id: conversation.contact_inbox_id)&.documento
    return true if confirmado.nil?

    da_ficha = Carteira::Apolice.where(account_id: conversation.account_id, contact_id: conversation.contact_id)
    da_ficha.where.not(dono_documento: nil).distinct.pluck(:dono_documento) == [confirmado]
  end
end
