# ATÉ ONDE A IA LÊ PARA TRÁS QUANDO A FICHA MUDA DE NÚMERO (#4147). No WhatsApp por QR Code a corretora troca o telefone da ficha, e a
# conversa segue a mesma, com o que o agente disse do seguro a quem estava antes. A partir da troca, a IA só lê o que veio depois. A
# equipe continua vendo tudo, e o agente consulta de novo e pede o CPF só se precisar.
#
# SÓ QUANDO O SEGURO JÁ FOI MOSTRADO antes da troca (`Carteira::Confirmacao#consultada_em`): o mais comum é a corretora corrigir o telefone
# da mesma pessoa, e sem consulta o agente não esquece nada. Com duas trocas, vale a mais recente.
#
# No e-mail é igual, com a troca do endereço da ficha, que é para onde a resposta vai. No WhatsApp oficial, no Instagram e no Messenger quem
# recebe é o do vínculo, e no site é a própria conversa: nenhuma delas é cortada para ela mesma.
module Carteira::CorteDoHistorico
  WHATSAPP = Carteira::NumeroDaConversa::TROCOU_EM
  EMAIL = Carteira::NumeroDaConversa::EMAIL_TROCOU_EM
  PRIMEIRO_EMAIL = Carteira::NumeroDaConversa::EMAIL_ENTROU_EM
  TROCAS = [WHATSAPP, EMAIL].freeze

  module_function

  # -> o instante do corte nesta conversa, ou nil: lê tudo.
  def desde(conversation) = cortes(conversation)[conversation.contact_inbox_id]

  def depois_de?(instante, conversation)
    corte = desde(conversation)
    corte.present? && corte > instante
  end

  # -> o corte mais recente entre as conversas da ficha, ou nil: nada é cortado. Para o que não diz de que conversa veio.
  def ultimo(conversation) = cortes(conversation).values.max

  # registro: um card da ficha. O título, o valor e o prazo dele foram escritos antes da troca. O primeiro e-mail da ficha não é troca: o
  # lembrete do card continua saindo.
  def de_antes?(registro, conversation)
    corte = cortes(conversation, TROCAS).values.max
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
  def cortes(conversation, marcas = [*TROCAS, PRIMEIRO_EMAIL])
    trocas = Contact.where(id: conversation.contact_id).pick(:additional_attributes).to_h.slice(*marcas).compact_blank
    return {} if trocas.empty?

    consultas = Carteira::Confirmacao.where(contact_inbox_id: ContactInbox.where(contact_id: conversation.contact_id).select(:id))
                                     .where.not(consultada_em: nil).includes(contact_inbox: :inbox)
    consultas.to_h { |consulta| [consulta.contact_inbox_id, corte(consulta, trocas.slice(*que_valem(consulta.contact_inbox, conversation)))] }
             .compact
  end

  def corte(consulta, trocas)
    ultima = trocas.values.map(&:to_f).max
    Time.zone.at(ultima) if ultima && Time.zone.at(ultima) > consulta.consultada_em
  end

  # As trocas que valem para um vínculo. Na conversa em que se responde, só a do endereço para onde a resposta vai; nas outras da ficha, o
  # WhatsApp dela mudou de dono. A do e-mail vale também para quem responde por e-mail: quem lê pode ser outra pessoa, mesmo no primeiro
  # e-mail da ficha.
  def que_valem(vinculo, conversation)
    por_email = conversation.inbox.email?
    email = (EMAIL if vinculo.inbox.email? || por_email)
    return [WHATSAPP, email, (PRIMEIRO_EMAIL if por_email)].compact if vinculo.id != conversation.contact_inbox_id

    whatsapp = (WHATSAPP if vinculo.inbox.channel.try(:waha_provider?) && !oficial?(conversation))
    [whatsapp, email].compact
  end

  def oficial?(conversation) = Autonomia::Agents::Operate::RitmoDoCanal.whatsapp_oficial?(conversation)

  private_class_method :cortes, :corte, :que_valem, :oficial?
end
