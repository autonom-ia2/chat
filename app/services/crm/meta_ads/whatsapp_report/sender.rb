# Envia o resumo ou o alerta ao número do dono (#1100, F4b), pela origem salva na configuração. Quem manda é o Crm::AvisoNoWhatsapp::Envio
# (#4010), o mesmo do aviso da venda: não cria contato nem conversa, e `send_uncertain` nunca é reenviado.
#
# No Oficial, só o modelo aprovado do tipo, com o nome exato e o idioma pt_BR. Sem ele, `template_not_approved` e nada sai; o envio nunca
# troca para texto livre. O teste não deixa a Marca: quem testa o resumo continua sendo atendido como sempre.
#
# Falha vira Error com o código que a tela e o `last_error` mostram.
class Crm::MetaAds::WhatsappReport::Sender
  Error = Crm::MetaAds::WhatsappReport::Settings::Error

  # `settings`: a do controller, para não montar de novo a lista de origens (cada WAHA é uma consulta).
  def initialize(connection, settings: nil)
    @connection = connection
    @settings = settings || Crm::MetaAds::WhatsappReport::Settings.new(connection)
    @builder = Crm::MetaAds::WhatsappReport::MessageBuilder.new(connection.account)
  end

  def send_summary(digest, test: false)
    origin = @settings.origin!
    envio = envio(('summary' unless test))
    return envio.texto(origin, @builder.summary_text(digest, test: test)) if origin.waha?

    envio.modelo(origin, modelo(origin, 'summary', @builder.summary_parameters(digest, test: test)))
  end

  def send_alert(alert)
    origin = @settings.origin!
    return envio('alert').texto(origin, @builder.alert_text(alert)) if origin.waha?

    envio('alert').modelo(origin, modelo(origin, 'alert', @builder.alert_parameters(alert)))
  end

  private

  def envio(caso)
    Crm::AvisoNoWhatsapp::Envio.new(account: @connection.account, phone: @connection.whatsapp_report_phone, aviso: caso && { 'caso' => caso })
  end

  def modelo(origin, kind, parameters)
    template = Crm::MetaAds::WhatsappReport::TemplateStatus.approved(origin.channel, kind)
    raise Error, 'template_not_approved' if template.nil?

    { name: template['name'], namespace: template['namespace'], lang_code: Crm::MetaAds::WhatsappReport::TemplateStatus::LANGUAGE,
      parameters: parameters }
  end
end
