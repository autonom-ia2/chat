# Vender na conversa (#4010): o aviso no WhatsApp que a pessoa deixou (Crm::MetaAdsSaleAlert#phone). Só com a venda ligada na conta.
#
# O sistema escolhe de onde sai: primeiro um número conectado pelo celular, que manda texto livre; depois o oficial, com o modelo aprovado.
# Se um falha com certeza, tenta o seguinte. Envio incerto não conta como avisado e não se repete: a pessoa receberia duas vezes.
module Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp
  ENVIO = Crm::AvisoNoWhatsapp::Envio
  # Outro número não resolve: pode ter saído, ou o telefone não tem WhatsApp.
  PARAM = [ENVIO::INCERTO, ENVIO::SEM_WHATSAPP].freeze

  module_function

  # dados: os do Crm::AvisoNoWhatsapp::Aviso. -> 1 quando o WhatsApp aceitou, 0 quando não. Uma falha aqui não desfaz o sino nem o toque
  # do navegador.
  def avisar(account, user, dados)
    return 0 unless Crm::MetaAds::ComentariosIa::Venda::Ativa.ligada?(account)

    phone = Crm::MetaAdsSaleAlert.where(account_id: account.id, user_id: user.id).pick(:phone)
    phone.present? && mandar(account, phone, dados) ? 1 : 0
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
    0
  end

  def mandar(account, phone, dados)
    origens = Crm::MetaAds::WhatsappReport::Origins.new(account).list
    return false if da_empresa?(account, origens, phone)

    aviso = Crm::AvisoNoWhatsapp::Aviso.new(account, dados)
    envio = ENVIO.new(account: account, phone: phone, aviso: dados)
    pelo_celular, oficiais = origens.partition(&:waha?)
    (pelo_celular + oficiais).any? do |origem|
      resultado = por(origem, envio, aviso)
      return false if PARAM.include?(resultado)

      resultado == true
    end
  end

  # -> true, o código da falha, ou nil sem o modelo aprovado.
  def por(origem, envio, aviso)
    return (envio.texto(origem, aviso.mensagem) if aviso.link) if origem.waha?

    modelo = Crm::AvisoNoWhatsapp::Modelo.preenchido(origem.inbox, aviso)
    envio.modelo(origem, modelo) if modelo
  rescue ENVIO::Error => e
    e.code
  end

  def da_empresa?(account, origens, phone)
    numero = Waha::Conexoes::Numero
    origens.any? { |origem| numero.comparavel(origem.phone_number) == numero.comparavel(phone) } ||
      Crm::AvisoNoWhatsapp::Numeros.new(account).da_empresa?(phone)
  end
end
