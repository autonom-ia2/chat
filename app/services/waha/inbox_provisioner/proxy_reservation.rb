# IP da Webshare do número (#1516) durante a criação da caixa (#2478). Guarda a reserva de antes de pedir o IP: o
# desfazer volta a ela quando a sessão continua no motor (sessão reaproveitada, ou nada remoto feito) e só solta a
# reserva quando a sessão saiu do motor ou não havia reserva antes.
class Waha::InboxProvisioner::ProxyReservation
  attr_reader :proxy

  def initialize(assigner, session)
    @assigner = assigner
    @session = session
  end

  def take
    @before = WhatsappProxy::Assignment.find_by(session_name: @session)&.attributes&.except('id', 'created_at', 'updated_at')
    @taken = true
    @proxy = @assigner.for(@session)
  end

  # O bloco `proxy` da sessão: o IP novo, ou o que a sessão reaproveitada já tinha. Sem nenhum dos dois (#3451), a espera pelo IP
  # fica gravada antes de a sessão ser criada, e o motor a cria parada (WhatsappProxy::Hold). Recurso desligado: nada muda.
  def session_proxy(remote)
    config = @proxy&.to_session_config || remote&.dig('config', 'proxy')
    @waiting = config.nil?
    WhatsappProxy::Hold.wait!(@assigner, @session) if @waiting
    config
  end

  # A espera já gravada antes de criar a sessão não é gravada de novo. A sessão reaproveitada com o proxy que já tinha fica
  # pendente sem alerta: está ligada, não parada.
  def confirm!
    return @assigner.mark_applied!(@session, @proxy) if @proxy

    @assigner.mark_pending!(@session, alert: false) unless @waiting
  end

  # Volta à reserva de antes, sob a mesma trava e as mesmas validações do Assigner: se outra conta pegou o IP antigo
  # nesse meio-tempo, a volta não acontece (o número fica com o IP novo) e o log diz por quê.
  def undo!(session_removed:)
    return unless @taken
    return @assigner.release!(@session) if session_removed || @before.nil?

    WhatsappProxy::Assignment.exclusively do
      record = WhatsappProxy::Assignment.find_or_initialize_by(session_name: @session)
      record.assign_attributes(@before)
      record.save!
    end
  rescue StandardError => e
    Rails.logger.error("[Waha] proxy undo skipped session=***#{@session.last(4)}: #{e.class}")
  end
end
