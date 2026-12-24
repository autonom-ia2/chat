# A cópia da conversa que sai por e-mail para a ficha (#4147): quem escreve pelo site e fecha a página recebe a resposta também no e-mail
# da ficha dele (ConversationReplyMailer), pode pedir a conversa inteira, e uma automação pode mandá-la (ActionService). Depois que a
# pessoa confirmou o CPF, a conversa tem o seguro dela, e o e-mail da ficha pode ser antigo ou de outra pessoa: a confirmação vale para a
# conversa, não para ele. A cópia só sai quando a ficha é mesmo a do segurado: tem seguro desse CPF, e de mais ninguém, e o e-mail dela é o
# de quando o seguro foi mostrado. Senão, a resposta fica só onde ele perguntou.
module Carteira::CopiaPorEmail
  # Na conversa em que mais de uma pessoa confirmou o CPF: o seguro de uma não vai no e-mail da outra.
  MAIS_DE_UMA_PESSOA = 'carteira_mais_de_uma_pessoa'.freeze

  # O canal de e-mail fica de fora: ali o e-mail é a própria conversa, e quem confere o endereço é Carteira::PessoaDoCanal.
  def self.pode?(conversation)
    return true if conversation.inbox.email?

    confirmacao = Carteira::Confirmacao.find_by(contact_inbox_id: conversation.contact_inbox_id)
    return true if confirmacao&.documento.nil?
    return false if mais_de_uma_pessoa?(conversation)
    return conversation.created_at > confirmacao.confirmada_em if de_outra_conversa?(conversation, confirmacao)

    return false if trocou_de_email?(conversation, confirmacao)

    da_ficha = Carteira::Apolice.where(account_id: conversation.account_id, contact_id: conversation.contact_id)
    da_ficha.where.not(dono_documento: nil).distinct.pluck(:dono_documento) == [confirmacao.documento]
  end

  # Outro CPF foi confirmado no vínculo (Carteira::Confirmacao). antes: quando o anterior foi confirmado. No site, só a conversa dele, que já
  # existia, tem o seguro dele: a que o outro abriu depois segue com a cópia.
  def self.outra_pessoa!(contact_inbox, antes)
    conversas = Conversation.where(contact_inbox_id: contact_inbox.id)
    conversas = conversas.where(created_at: ..antes) if contact_inbox.inbox.web_widget?
    # Uma por vez, para não segurar uma conversa à espera de outra.
    conversas.ids.each do |id|
      Conversation.where(id: id).update_all( # rubocop:disable Rails/SkipsModelValidations
        ["additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) || ?::jsonb", { MAIS_DE_UMA_PESSOA => true }.to_json]
      )
    end
  end

  # A conversa inteira, pedida para o e-mail que era o da ficha: com seguro nela, só vai se ele ainda for. A que vai a outro endereço, ou
  # que a equipe manda à mão, sai sempre.
  def self.ainda_para?(email, conversation)
    return true if conversation.inbox.email? || !Carteira::Confirmacao.exists?(contact_inbox_id: conversation.contact_inbox_id)

    email.to_s.casecmp?(Contact.where(id: conversation.contact_id).pick(:email).to_s) && pode?(conversation)
  end

  def self.da_ficha?(email, contact) = email.to_s.casecmp?(contact&.email.to_s)

  # No site cada conversa confirma a sua, e o navegador guarda só a última: a conversa aberta depois dela não tem seguro nenhum, e a cópia
  # sai como sempre. A de antes pode ter o de outra pessoa que usou o mesmo navegador.
  def self.de_outra_conversa?(conversation, confirmacao)
    conversation.inbox.web_widget? && confirmacao.numero != Carteira::PessoaDoCanal.new(conversation).chave
  end

  # Lido do banco, depois da confirmação: a conversa carregada pode ser de antes da marca.
  def self.mais_de_uma_pessoa?(conversation)
    Conversation.where(id: conversation.id).pick(:additional_attributes).to_h.key?(MAIS_DE_UMA_PESSOA)
  end

  # Lido do banco: a ficha carregada pode ser de antes da troca.
  def self.trocou_de_email?(conversation, confirmacao)
    marcas = [Carteira::NumeroDaConversa::EMAIL_TROCOU_EM, Carteira::NumeroDaConversa::EMAIL_ENTROU_EM]
    marca = Contact.where(id: conversation.contact_id).pick(:additional_attributes).to_h.values_at(*marcas).map(&:to_f).max
    marca > conversation.created_at.to_f && marca > confirmacao.consultada_em.to_f
  end
  private_class_method :de_outra_conversa?, :mais_de_uma_pessoa?, :trocou_de_email?
end
