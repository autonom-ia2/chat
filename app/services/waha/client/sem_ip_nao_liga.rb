# Caixa sem IP (#3451, WhatsappProxy::Hold): ligada sem o IP da Webshare, a sessão sairia pelo IP do servidor, o mesmo de
# todas as caixas. Todo caminho que liga uma sessão passa por aqui: criar ligada, ligar e religar. A sessão que espera IP fica
# parada; a reconciliação dá o IP, grava o proxy e só então liga, e a tela diz que está preparando.
module Waha::Client::SemIpNaoLiga
  def create_session(name, start: true, **)
    super(name, start: start && !segurada?(name), **)
  end

  # `proxy_conferido`: só o WhatsappProxy::SessionUpdater, depois de conferir no motor o proxy que acabou de gravar.
  def start_session(name, proxy_conferido: false, **)
    return if !proxy_conferido && segurada?(name)

    super(name, **)
  end

  # Religar a sessão parada também a liga. A que já estava ligada (nasceu sem proxy antes do #3451) religa como sempre.
  def restart_session(name)
    return if segurada?(name, so_parada: true)

    super
  end

  private

  def segurada?(name, so_parada: false)
    return false unless WhatsappProxy::Hold.held?(name)
    return false if so_parada && !parada?(name)

    Rails.logger.info("[Waha] session=***#{name.to_s.last(4)} espera IP da Webshare: não liga agora")
    true
  end

  # Sem resposta do motor, conta como parada: na dúvida, não liga sem IP.
  def parada?(name)
    get_session(name).to_h['status'] == 'STOPPED'
  rescue Waha::Client::Error
    true
  end
end
