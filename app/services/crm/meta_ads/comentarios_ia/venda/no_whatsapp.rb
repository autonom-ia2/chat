# Vender na conversa (#4010): um aviso no WhatsApp que cada pessoa deixou (Crm::MetaAdsSaleAlert#phone). Só com a venda ligada na conta.
#
# O sistema escolhe de onde sai: primeiro um número conectado pelo celular, que manda texto livre; depois o oficial, com o modelo aprovado.
# Se um falha com certeza, tenta o seguinte. Envio incerto não conta como avisado e não se repete: a pessoa receberia duas vezes. Um objeto
# por aviso: os números são perguntados ao motor uma vez só, e o mesmo telefone em dois usuários recebe uma mensagem.
class Crm::MetaAds::ComentariosIa::Venda::NoWhatsapp
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  ENVIO = Crm::AvisoNoWhatsapp::Envio
  NUMERO = Waha::Conexoes::Numero
  # Outro número não resolve: pode ter saído, ou o telefone não tem WhatsApp.
  PARAM = [ENVIO::INCERTO, ENVIO::SEM_WHATSAPP].freeze

  # dados: os do Crm::AvisoNoWhatsapp::Aviso.
  def initialize(account, dados)
    @account = account
    @dados = dados
    @aviso = Crm::AvisoNoWhatsapp::Aviso.new(account, dados)
    @tentados = Set.new
  end

  # -> 1 quando o WhatsApp aceitou, 0 quando não. Uma falha aqui não desfaz o sino nem o toque do navegador.
  def avisar(user)
    return 0 unless VENDA::Ativa.ligada?(@account)

    phone = Crm::MetaAdsSaleAlert.where(account_id: @account.id, user_id: user.id).pick(:phone)
    phone.present? && @tentados.add?(NUMERO.comparavel(phone)) && mandar(phone) ? 1 : 0
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
    0
  end

  private

  def mandar(phone)
    return false if @aviso.frase.blank? || da_empresa?(phone)

    envio = ENVIO.new(account: @account, phone: phone, aviso: @dados)
    origens.partition(&:waha?).flatten.any? do |origem|
      resultado = por(origem, envio)
      return false if PARAM.include?(resultado)

      resultado == true
    end
  end

  # -> true, o código da falha, ou nil sem o modelo aprovado.
  def por(origem, envio)
    return envio.texto(origem, @aviso.mensagem) if origem.waha?

    modelo = Crm::AvisoNoWhatsapp::Modelo.preenchido(origem.inbox, @aviso)
    return envio.modelo(origem, modelo) if modelo

    # O oficial conectado depois de ela deixar o telefone: o próximo aviso já o encontra.
    VENDA::ModeloDoWhatsappJob.perform_later(@account.id, origem.inbox.id)
    nil
  rescue ENVIO::Error => e
    e.code
  end

  def origens
    @origens ||= Crm::MetaAds::WhatsappReport::Origins.new(@account).list
  end

  def da_empresa?(phone)
    origens.any? { |origem| NUMERO.comparavel(origem.phone_number) == NUMERO.comparavel(phone) } ||
      Crm::AvisoNoWhatsapp::Numeros.new(@account).da_empresa?(phone)
  end
end
