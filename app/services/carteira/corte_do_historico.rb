# ATÉ ONDE A IA LÊ PARA TRÁS QUANDO A FICHA MUDA DE NÚMERO (#4147). No WhatsApp por QR Code a corretora troca o telefone da ficha, e a
# conversa segue a mesma, com o que o agente disse do seguro a quem estava antes. A partir da troca, a IA só lê o que veio depois. A
# equipe continua vendo tudo, e o agente consulta de novo e pede o CPF só se precisar.
#
# SÓ QUANDO O SEGURO JÁ FOI MOSTRADO antes da troca (`Carteira::Confirmacao#consultada_em`): o mais comum é a corretora corrigir o telefone
# da mesma pessoa, e sem consulta o agente não esquece nada. Com duas trocas, vale a mais recente.
#
# No WhatsApp oficial o número é o do vínculo, e não muda: a conversa dele nunca é cortada para ela mesma.
module Carteira::CorteDoHistorico
  module_function

  # -> o instante do corte nesta conversa, ou nil: lê tudo. Lido do banco: a ficha carregada pode ser de antes da troca.
  def desde(conversation)
    trocou = trocou_em(conversation)
    trocou if trocou && mostrados(conversation, trocou).include?(conversation.contact_inbox_id)
  end

  def depois_de?(instante, conversation)
    corte = desde(conversation)
    corte.present? && corte > instante
  end

  # registros: mensagens ou ligações desta conversa. -> as que a IA pode ler.
  def nesta(registros, conversation)
    corte = desde(conversation)
    corte ? registros.where(created_at: corte..) : registros
  end

  # registros: mensagens ou ligações de várias conversas da mesma ficha, sem ordem nem limite.
  def na_ficha(registros, conversation)
    trocou = trocou_em(conversation)
    vinculos = trocou ? mostrados(conversation, trocou) : []
    return registros if vinculos.empty?

    cortadas = Conversation.where(account_id: conversation.account_id, contact_inbox_id: vinculos).select(:id)
    registros.where.not(conversation_id: cortadas).or(registros.where(created_at: trocou..))
  end

  def trocou_em(conversation)
    epoca = Contact.where(id: conversation.contact_id).pick(:additional_attributes).to_h[Carteira::NumeroDaConversa::TROCOU_EM]
    Time.zone.at(epoca.to_f) if epoca.present?
  end

  # Os vínculos da ficha em que o agente já tinha mostrado seguro.
  def mostrados(conversation, trocou)
    vinculos = Carteira::Confirmacao.where(contact_inbox_id: ContactInbox.where(contact_id: conversation.contact_id).select(:id),
                                           consultada_em: ...trocou).pluck(:contact_inbox_id)
    oficial = Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)
    oficial ? vinculos - [conversation.contact_inbox_id] : vinculos
  end

  private_class_method :trocou_em, :mostrados
end
