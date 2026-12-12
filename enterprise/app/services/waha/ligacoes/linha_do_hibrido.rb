# A linha da ligação na caixa oficial com o WhatsApp Híbrido (#3748, D1). Na caixa WAHA comum, quem cria a linha é o
# conector da caixa (Waha::RichNative::Inbound::Call). A sessão do Híbrido não tem conector, então o painel cria o
# contato, a conversa e a linha no toque, pelo mesmo caminho da caixa oficial: Whatsapp::InboundCallIdentityBuilder e
# ContactInboxSourceIdResolver, os mesmos da ligação da Meta e da mensagem. Assim, o contato é o mesmo que as
# mensagens criam, e a conversa é a mesma em que o cliente escreve.
# Quem liga com o WhatsApp escondendo o telefone chega como `@lid`: a sessão do Híbrido diz o telefone. Sem telefone,
# nada é criado e a ligação toca só no celular, como antes.
# No fim sem ninguém do painel nem a agente de IA atender, a linha diz "perdida" ou "recusada"; o fim que chega antes do
# toque também deixa a linha "perdida" (na caixa WAHA comum, isso também é o conector quem escreve). De contato
# bloqueado, nada.
module Waha::Ligacoes::LinhaDoHibrido
  SUMMARY_KEY = Waha::RichNative::Inbound::Call::SUMMARY_KEY
  LID = '@lid'.freeze
  # Recusada no painel, no celular da empresa ou pelo motor: o mesmo grupo do cartão (stores/ligacoesWaha: RECUSADA).
  RECUSADA = %w[agent_rejected rejected_here rejected_elsewhere].freeze
  # A consulta do `@lid` acontece com a ligação tocando: curta, e sem repetir.
  PRAZO_DO_LID = 5

  module_function

  # A linha desta ligação (criada agora ou por um toque repetido ao mesmo tempo), ou nil sem telefone.
  def criar!(inbox, call_id, endereco)
    telefone = telefone(inbox, endereco)
    return if telefone.nil?

    contact_inbox = contato(inbox, telefone)
    # Como a mensagem da Cloud (IncomingMessageBaseService): de contato bloqueado, nada chega ao painel.
    return if contact_inbox.contact.blocked?

    contact_inbox.with_lock do
      Waha::Ligacoes::LinhaDaConversa.achar(inbox, call_id) || escrever!(conversa(inbox, contact_inbox), call_id)
    end
  end

  def terminou!(inbox, call_id, end_reason)
    estado = RECUSADA.include?(end_reason) ? 'declined' : 'missed'
    Waha::Ligacoes::LinhaDaConversa.atualizar!(inbox, call_id, estado, {})
  end

  # O painel fechou a ligação recebida sem conversa (recusada no painel, toque esgotado, o motor a perdeu). Na caixa
  # WAHA comum, o conector escreve isso na linha; no Híbrido, ninguém mais. Atendida, quem fechou escreve o resto.
  def sem_conversa!(call)
    return if call.outgoing? || call.started_at.present? || !Waha::Ligacoes::Caixa.hibrida?(call.inbox)

    terminou!(call.inbox, call.provider_call_id, call.end_reason)
  end

  # O fim chegou antes do toque: a ligação não toca, mas a conversa mostra que o cliente ligou.
  def perdida!(inbox, call_id, endereco)
    terminou!(inbox, call_id, nil) if criar!(inbox, call_id, endereco)
  end

  # Os dígitos do telefone de quem liga, ou nil.
  def telefone(inbox, endereco)
    endereco = endereco.to_s
    endereco = do_lid(inbox, endereco) if endereco.end_with?(LID)
    digitos = endereco.split('@').first.to_s
    digitos if digitos.present? && digitos.delete('0-9').empty?
  end

  def do_lid(inbox, lid)
    motor = Waha::Ligacoes::Motor.new(inbox)
    motor.client.phone_of_lid(session: motor.sessao, lid: lid, timeout: PRAZO_DO_LID, max_retries: 0).to_h['pn'].to_s
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha:ligacao] híbrido sem o telefone do lid inbox=#{inbox.id}: #{e.class}")
    ''
  end

  def contato(inbox, telefone)
    identidade = Whatsapp::InboundCallIdentityBuilder.new(inbox: inbox, params: {}).perform({ from: telefone }.with_indifferent_access)
    ContactInboxSourceIdResolver.new(inbox: inbox, source_ids: identidade[:source_ids], contact_attributes: identidade[:contact_attributes],
                                     prefer_first_source_id: true).perform
  end

  # A regra de continuidade da mensagem (Whatsapp::IncomingMessageBaseService#set_conversation): a conversa da mesma
  # identidade; com a caixa em conversa única, a última; senão, a última não resolvida.
  def conversa(inbox, contact_inbox)
    conversas = contact_inbox.conversations
    existente = inbox.lock_to_single_conversation ? conversas.last : conversas.where.not(status: :resolved).last
    existente || inbox.account.conversations.create!(inbox: inbox, contact_inbox: contact_inbox, contact: contact_inbox.contact)
  end

  def escrever!(conversa, call_id)
    resumo = Waha::RichNative::Inbound::Call.summary(call_id.to_s, 'ringing', false, Time.current.iso8601)
    linha = conversa.messages.build(account_id: conversa.account_id, inbox_id: conversa.inbox_id, message_type: :activity,
                                    content: Waha::RichNative::Inbound::Call.text_for(conversa.account, resumo),
                                    content_attributes: { SUMMARY_KEY => resumo })
    # Escrita interna: sem a marca, o Waha::RichNative::ContractGuard tira o `waha_call_summary` na criação.
    Waha::RichNative::InternalWrite.mark!(linha).save!
    linha
  end
end
