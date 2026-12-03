# #3330 — quando o WhatsApp informa o nome mais tarde, o nome automático do contato é trocado.
#
# Gatilho (`after_commit` de Message, config/initializers/waha_nome_do_contato.rb): mensagem do cliente ou da equipe, pelo
# painel ou pelo celular, numa caixa WAHA, com o contato ainda de nome automático (Waha::NomeAutomatico). O
# Waha::NomeDoContatoJob pergunta ao motor e grava o nome da agenda do celular ou, sem ele, o do perfil. Nome escrito por
# pessoa não dispara nada e é conferido de novo na hora de gravar, com o contato travado.
#
# Espaçamento: 1 busca por contato por hora e 1 consulta por sessão a cada 5 s; sem vaga, o job volta para a fila. O
# histórico importado (`history_import`) não dispara, como os outros efeitos da Message, nem o envio de campanha, que
# seria uma consulta por pessoa da lista: o nome dela é buscado quando ela responder. A falha do motor vira SemResposta,
# só com a classe e o status: a mensagem do Waha::Client::Error traz o telefone no endereço do pedido, e o ActiveJob põe a
# mensagem do erro no log ao tentar de novo.
class Waha::NomeDoContato
  # Outra consulta usou a vez da sessão: o job tenta de novo daqui a pouco.
  class SemVaga < StandardError; end
  # O motor não respondeu ou recusou a consulta.
  class SemResposta < StandardError; end

  INTERVALO = 1.hour
  RITMO = 5.seconds
  ESPERA = 5.seconds
  TIMEOUT = 5
  DE_CAMPANHA = %w[campaign_id whatsapp_api_campaign_id].freeze

  def self.after_commit(message)
    return unless buscar_para?(message)

    contato_id = contato_de(message).id
    return unless ::Redis::Alfred.set("waha:nome_do_contato:#{contato_id}", 1, nx: true, ex: INTERVALO.to_i)

    Waha::NomeDoContatoJob.set(wait: ESPERA).perform_later(contato_id, message.inbox_id)
  rescue StandardError => e
    # A mensagem já está gravada: uma falha da fila aqui viraria erro para o conector, que criaria a mensagem de novo.
    Rails.logger.error("[waha] nome do contato (gatilho) #{e.class}")
  end

  def self.buscar_para?(message)
    return false unless mensagem_de_conversa?(message) && Waha::RichNative::Inbound.waha_inbox?(message)

    contato = contato_de(message)
    contato.is_a?(Contact) && Waha::NomeAutomatico.automatico?(contato.name, contato)
  end

  def self.mensagem_de_conversa?(message)
    (message.incoming? || message.outgoing?) && !message.content_attributes.to_h['history_import'] &&
      message.additional_attributes.to_h.values_at(*DE_CAMPANHA).none?
  end

  # Na mensagem da equipe, quem envia é o atendente: o contato é o da conversa.
  def self.contato_de(message)
    message.incoming? ? message.sender : message.conversation.contact
  end

  def initialize(contact:, inbox:, client: ConversaCanal::ClienteDoMotor.para(inbox.channel))
    @contact = contact
    @inbox = inbox
    @client = client
  end

  def perform
    return unless sessao && chat_id && Waha::NomeAutomatico.automatico?(@contact.name, @contact)
    raise SemVaga unless ::Redis::Alfred.set("waha:nome_do_contato:ritmo:#{sessao}", 1, nx: true, ex: RITMO.to_i)

    trocar(escolha)
  end

  # O nome que o contato deve ter agora, perguntando ao motor.
  def escolha
    dados = @client.contact(session: sessao, chat_id: chat_id, timeout: TIMEOUT).to_h
    Waha::NomeAutomatico.escolher(@contact, agenda: dados['name'], perfil: dados['pushname'] || dados['pushName'])
  rescue Waha::Client::Error => e
    raise SemResposta, "#{e.class} status=#{e.status.inspect}", cause: nil
  end

  def sessao
    @inbox.channel.additional_attributes.to_h['session'].presence
  end

  # O endereço por onde o motor conhece o contato: o número que o próprio WhatsApp informou (com ou sem o nono dígito), o
  # telefone gravado e, para quem só tem o `@lid`, ele mesmo. Grupo, canal e transmissão não têm nome de pessoa.
  def chat_id
    enderecos = [*Waha::ContactChatId.values(@contact, :jid), do_telefone, *Waha::ContactChatId.values(@contact, :chat_id),
                 @contact.custom_attributes.to_h[Waha::ContactChatId::LID]]
    enderecos.find { |endereco| Waha::NomeAutomatico.codigo?(endereco) }
  end

  private

  def do_telefone
    digitos = @contact.phone_number.to_s.delete('^0-9')
    "#{digitos}#{Waha::AgendaDoContato::PN_SUFFIX}"
  end

  def trocar(escolha)
    @contact.with_lock do
      next unless Waha::NomeAutomatico.automatico?(@contact.name, @contact)

      @contact.update!(name: escolha.nome) unless escolha.nome == @contact.name
    end
  end
end
