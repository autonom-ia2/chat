# Os números de WhatsApp da conta, para o aviso (#4010), sem ir ao motor: serve no meio de uma resposta e na tela. Quem envia pergunta ao
# motor (Crm::MetaAds::WhatsappReport::Origins).
class Crm::AvisoNoWhatsapp::Numeros
  NUMERO = Waha::Conexoes::Numero
  CAIXAS = %w[Channel::Api Channel::Whatsapp Channel::TwilioSms].freeze

  def initialize(account)
    @account = account
  end

  # Um aviso para este telefone pode sair agora.
  def alcanca?(phone)
    algum_no_ar? && !da_empresa?(phone)
  end

  # Há de onde mandar: um número conectado pelo celular, ou um oficial com o modelo aprovado.
  def algum_no_ar?
    return @algum_no_ar if defined?(@algum_no_ar)

    @algum_no_ar = (Waha::Config.enabled? && pelo_celular.any? { |inbox| Waha::Conexao.no_ar?(inbox) }) ||
                   oficiais.any? { |inbox| Crm::AvisoNoWhatsapp::Modelo.aprovado(inbox) }
  end

  # O telefone é de uma caixa da própria empresa. Mensagem para si mesmo não avisa, e para outra caixa viraria conversa com o agente.
  def da_empresa?(phone)
    procurado = NUMERO.comparavel(phone)
    procurado.present? && caixas.any? { |inbox| NUMERO.comparavel(numero_da(inbox)) == procurado }
  end

  # As caixas do oficial que podem mandar modelo.
  def oficiais
    caixas.select { |inbox| Whatsapp::Templates::MetaClient.supported?(inbox) && !inbox.channel.reauthorization_required? }
  end

  private

  def caixas
    @caixas ||= @account.inboxes.where(channel_type: CAIXAS).includes(:channel, :waha_conexao_aberta).order(:id)
                        .select { |inbox| !inbox.channel.is_a?(Channel::Api) || inbox.channel.waha_provider? }
  end

  def pelo_celular
    caixas.select { |inbox| inbox.channel.is_a?(Channel::Api) }
  end

  # Na caixa em que alguém conectou outro celular, vale o número de agora, não o do nome da sessão.
  def numero_da(inbox)
    return inbox.channel.phone_number unless inbox.channel.is_a?(Channel::Api)

    Waha::Conexoes::NumeroTrocado.numero(inbox.id) || inbox.channel.additional_attributes.to_h['session']
  end
end
