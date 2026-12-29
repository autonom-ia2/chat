# #4265, decisão do Rodrigo em 29/12/2026: a mensagem que o cliente mandou por uma lista de transmissão do WhatsApp
# aparece na conversa dele e avisa a equipe, mas não faz o robô começar a conversar: quase sempre é propaganda. Se o robô
# já atendia aquele cliente nas últimas 24 h, ele responde como em qualquer mensagem.
#
# O conector marca a mensagem (CHAVE). Aqui, na criação, fica decidido se ela é só da equipe (COM_A_EQUIPE), uma vez só:
# quem pergunta depois (robô, saudação, automação) lê a mesma resposta. As duas chaves só valem vindas do conector.
class Waha::ListaDeTransmissao
  CHAVE = 'waha_broadcast_list'.freeze
  COM_A_EQUIPE = 'c2y_lista_com_a_equipe'.freeze
  ATENDIA_HA = 24.hours
  # Disparo de campanha em nome do robô não é ele atendendo (a mesma régua de Message#public_bot_reply?).
  SEM_CAMPANHA = "(messages.additional_attributes -> 'campaign_id') IS NULL AND " \
                 "(messages.additional_attributes -> 'whatsapp_api_campaign_id') IS NULL".freeze

  def self.before_create(message)
    atributos = message.content_attributes.to_h
    return unless atributos.key?(CHAVE) || atributos.key?(COM_A_EQUIPE)

    marcas = {}
    if atributos[CHAVE] == true && recebida_do_conector?(message)
      marcas = { CHAVE => true, COM_A_EQUIPE => (true unless robo_atendendo?(message.conversation)) }.compact
    end
    message.content_attributes = atributos.except(CHAVE, COM_A_EQUIPE).merge(marcas)
  end

  def self.recebida_do_conector?(message)
    message.incoming? && Waha::RichNative::Inbound.waha_inbox?(message) && Waha::RichNative::Inbound.from_connector?(message)
  end

  def self.com_a_equipe?(message)
    message.content_attributes.to_h[COM_A_EQUIPE].present?
  end

  # A conversa fica aberta e sai do nome do robô, que não vai responder: aparece em "Não atribuídas" e entra na
  # distribuição da equipe. A que já espera uma pessoa (passagem) continua como está, e a que tem pergunta do cliente
  # para o robô responder segue com ele.
  def self.entregar_a_equipe(conversation)
    return if pergunta_com_o_robo?(conversation)

    ja_aberta = conversation.open?
    conversation.status = :open
    conversation.ai_assignee = nil unless conversation.bot_handoff_waiting?
    return unless conversation.changed?

    conversation.save!
    # Ao abrir, a distribuição automática já corre sozinha; a que nasceu aberta no nome do robô precisa ser chamada.
    conversation.distribuir_a_equipe if ja_aberta
  end

  # As mensagens de `escopo` menos as que são só da equipe (a propaganda não é o cliente respondendo).
  def self.sem_as_da_equipe(escopo)
    marca = Waha::RichNative::JsonColumn.text('messages.content_attributes', :json, COM_A_EQUIPE)
    escopo.where("COALESCE(#{marca}, '') <> 'true'")
  end

  # A conversa segue com o robô (ninguém da equipe no nome nem chamado) e ele escreveu ao cliente nas últimas 24 h.
  def self.robo_atendendo?(conversation)
    return false if conversation.resolved? || conversation.assignee_id.present? || conversation.bot_handoff_waiting?

    conversation.messages.outgoing.where(private: false, sender_type: 'AgentBot', created_at: ATENDIA_HA.ago..)
                .where(SEM_CAMPANHA).exists?
  end

  # O cliente escreveu fora da lista há pouco, e a conversa segue aberta: a resposta do robô pode estar a caminho.
  # À que veio no histórico (#3326) ele não responde.
  def self.pergunta_com_o_robo?(conversation)
    return false if conversation.resolved?

    sem_as_da_equipe(conversation.messages.sem_importadas.incoming.where(created_at: ATENDIA_HA.ago..)).exists?
  end
end
