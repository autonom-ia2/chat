# Manda um aviso ao WhatsApp de alguém da equipe (#4010), pela origem que quem chama escolheu
# (Crm::MetaAds::WhatsappReport::Origins). Uma peça só para o aviso da venda no Direct e para o resumo dos Anúncios. Não cria contato nem
# conversa: quem recebe é da equipe, não um cliente, e uma conversa dispararia agente, automação e follow-up.
#
# - Conectado pelo celular (WAHA): confere o número no WhatsApp (resolve o nono dígito), gera o id e manda texto livre. Sem resposta do
#   envio (`Waha::Client::Timeout`) não dá para saber se saiu: vira `send_uncertain`, e ninguém reenvia.
# - Oficial: só o modelo aprovado que quem chama escolheu. Nunca troca para texto livre.
#
# Com `aviso`, a Marca guarda por 24 h que este número recebeu um aviso, também quando o envio é incerto: pode ter chegado.
#
# Falha vira Error com um código. No log vai só a classe do erro e o número mascarado: a URL do WAHA leva o número.
class Crm::AvisoNoWhatsapp::Envio
  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(code)
    end
  end

  INCERTO = 'send_uncertain'.freeze
  FALHOU = 'send_failed'.freeze
  SEM_WHATSAPP = 'whatsapp_number_not_found'.freeze

  # Falhas de rede no Oficial: o pedido não chegou à Meta (nada saiu) ou a conexão caiu no meio (pode ter saído).
  CLOUD_NOT_SENT = [SocketError, Net::OpenTimeout, Errno::ECONNREFUSED, HTTParty::Error].freeze
  CLOUD_UNCERTAIN = [Net::ReadTimeout, Net::WriteTimeout, Errno::ECONNRESET, Errno::EPIPE, OpenSSL::SSL::SSLError].freeze

  # phone: E.164. aviso: o que a Marca guarda ({ 'caso' => ... }, ver Aviso), ou nil para não marcar (o envio de teste).
  def initialize(account:, phone:, aviso: nil)
    @account = account
    @phone = phone
    @aviso = aviso
  end

  def texto(origin, text)
    client = Waha::Client.new
    chat_id = chat_id_de(client, origin.session)
    id = antes_do_envio { client.new_message_id(origin.session) }
    marcando { mandar_texto(client, session: origin.session, chat_id: chat_id, text: text, id: id) }
  end

  # template: { name:, namespace:, lang_code:, parameters: }, como o provedor recebe.
  def modelo(origin, template)
    marcando { mandar_modelo(origin.channel, template) }
  end

  private

  def digits
    @phone.delete_prefix('+')
  end

  # Antes do envio, um Timeout ainda é falha clara: nada saiu.
  def chat_id_de(client, session)
    result = antes_do_envio { client.check_contact_exists(phone: digits, session: session) }.to_h
    raise Error, SEM_WHATSAPP unless ActiveModel::Type::Boolean.new.cast(result['numberExists']) && result['chatId'].present?

    result['chatId']
  end

  def antes_do_envio
    yield
  rescue Waha::Client::Error => e
    falhou!(FALHOU, e)
  end

  def mandar_texto(client, **mensagem)
    client.send_text(**mensagem)
  rescue Waha::Client::Timeout => e
    falhou!(INCERTO, e)
  rescue Waha::Client::Error => e
    falhou!(FALHOU, e)
  end

  def mandar_modelo(channel, template)
    raise Error, FALHOU if channel.send_template(digits, template, nil).blank?
  rescue *CLOUD_UNCERTAIN => e
    falhou!(INCERTO, e)
  rescue *CLOUD_NOT_SENT => e
    falhou!(FALHOU, e)
  end

  def marcando
    yield
    marcar
    true
  rescue Error => e
    marcar if e.code == INCERTO
    raise
  end

  def marcar
    Crm::AvisoNoWhatsapp::Marca.gravar(@account.id, @phone, @aviso) if @aviso
  end

  def falhou!(code, error)
    Rails.logger.warn("[aviso_no_whatsapp] #{code} account=#{@account.id} to=#{CampaignImports::PhoneMask.mask(@phone)} error=#{error.class}")
    raise Error, code
  end
end
