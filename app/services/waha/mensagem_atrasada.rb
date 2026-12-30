# #4265, decisão do Rodrigo em 29/12/2026: o robô fica quieto se a equipe já respondeu. Com o painel fora, o conector
# guarda a mensagem do cliente e a entrega depois. Se nesse meio-tempo alguém da equipe respondeu, pelo painel ou pelo
# celular, o robô não responde àquela mensagem: ela só aparece. A próxima do cliente segue a regra de sempre.
#
# O conector manda a hora em que cada mensagem foi escrita (CHAVE, segundos) e marca a que saiu pela API do motor
# (PELA_API: robô de fora, não é a equipe). As duas só valem vindas dele; sem a hora (motor antigo), nada muda.
class Waha::MensagemAtrasada
  CHAVE = 'waha_sent_at'.freeze
  PELA_API = 'waha_from_api'.freeze
  ATRASO = 1.minute
  # A resposta que a equipe deu pelo celular chega logo atrás da mensagem do cliente, na mesma fila do conector.
  ESPERA = 20.seconds

  def self.before_create(message)
    atributos = message.content_attributes.to_h
    return unless atributos.key?(CHAVE) || atributos.key?(PELA_API)

    do_conector = Waha::RichNative::Inbound.waha_inbox?(message) && Waha::RichNative::Inbound.from_connector?(message)
    marcas = do_conector ? marcas_validas(atributos) : {}
    message.content_attributes = atributos.except(CHAVE, PELA_API).merge(marcas)
  end

  def self.marcas_validas(atributos)
    marcas = {}
    marcas[CHAVE] = atributos[CHAVE] if atributos[CHAVE].is_a?(Integer) && atributos[CHAVE].positive?
    marcas[PELA_API] = true if atributos[PELA_API] == true
    marcas
  end

  # O histórico (#3326) não diz se a nossa saiu pela API do motor. A entrega ao vivo da mesma mensagem diz, e a trazida fica com a
  # marca, sem evento nem aviso. Só o conector chega aqui (Waha::UmaVezSo).
  def self.anotar_origem(message, marcas)
    return unless message.importada? && marcas.with_indifferent_access[PELA_API] == true

    message.update_columns(content_attributes: message.content_attributes.to_h.merge(PELA_API => true)) # rubocop:disable Rails/SkipsModelValidations
  end

  def self.escrita_em(message)
    segundos = message.content_attributes.to_h[CHAVE]
    Time.zone.at(segundos) if segundos.is_a?(Integer)
  end

  def self.atrasada?(message)
    hora = escrita_em(message)
    message.incoming? && hora.present? && message.created_at - hora > ATRASO
  end

  # Alguém da equipe escreveu ao cliente depois da hora desta mensagem? Em qualquer conversa dele na caixa: a equipe pode
  # ter respondido e resolvido, e a atrasada abrir outra. Só a atrasada: a que chegou na hora segue a regra de sempre.
  def self.respondida?(message)
    return false unless atrasada?(message)

    # A hora do WhatsApp vem em segundos inteiros: no mesmo segundo não dá para saber quem veio primeiro.
    depois = escrita_em(message) + 1.second
    conversas = Conversation.where(inbox_id: message.inbox_id, contact_id: message.conversation.contact_id).select(:id)
    Message.where(account_id: message.account_id, conversation_id: conversas, created_at: depois..)
           .outgoing.where(private: false, sender_type: ['User', nil])
           .any? { |resposta| da_equipe?(resposta) && (escrita_em(resposta) || resposta.created_at) >= depois }
  end

  # A que a equipe deu pelo celular e veio no histórico (#3326) entra sem autor, e responde também pela entrega ao vivo dela.
  def self.da_equipe?(resposta)
    pessoa = Autonomia::Agents::Operate::PessoaDaEquipe
    return false if resposta.failed? || resposta.content_attributes.to_h[PELA_API].present?

    pessoa.da_pessoa?(resposta) || (resposta.importada? && pessoa.eco_do_celular?(resposta))
  end
end
