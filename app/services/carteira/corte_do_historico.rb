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

  # -> o instante do corte nesta conversa, ou nil: lê tudo.
  def desde(conversation) = cortes(conversation)[conversation.contact_inbox_id]

  def depois_de?(instante, conversation)
    corte = desde(conversation)
    corte.present? && corte > instante
  end

  # -> o corte mais recente entre as conversas da ficha, ou nil: nada é cortado. Para o que não diz de que conversa veio.
  def ultimo(conversation) = cortes(conversation).values.max

  # registro: um card da ficha. O título, o valor e o prazo dele foram escritos antes da troca.
  def de_antes?(registro, conversation)
    corte = ultimo(conversation)
    corte.present? && registro.created_at < corte
  end

  # registros: mensagens ou ligações desta conversa. -> as que a IA pode ler.
  def nesta(registros, conversation)
    corte = desde(conversation)
    corte ? registros.where(created_at: corte..) : registros
  end

  # registros: mensagens ou ligações de várias conversas da mesma ficha.
  def na_ficha(registros, conversation)
    cortes(conversation).reduce(registros) do |lidos, (vinculo, corte)|
      dele = Conversation.where(account_id: conversation.account_id, contact_inbox_id: vinculo).select(:id)
      lidos.where.not(conversation_id: dele).or(lidos.where(created_at: corte..))
    end
  end

  # { vínculo da ficha em que o agente já tinha mostrado seguro => o corte dele }. Lido do banco: a ficha carregada pode ser de antes da
  # troca.
  def cortes(conversation)
    epoca = Contact.where(id: conversation.contact_id).pick(:additional_attributes).to_h[Carteira::NumeroDaConversa::TROCOU_EM]
    return {} if epoca.blank?

    trocou = Time.zone.at(epoca.to_f)
    vinculos = Carteira::Confirmacao.where(contact_inbox_id: ContactInbox.where(contact_id: conversation.contact_id).select(:id),
                                           consultada_em: ...trocou).pluck(:contact_inbox_id)
    vinculos -= [conversation.contact_inbox_id] if Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)
    vinculos.index_with(trocou)
  end

  private_class_method :cortes
end
