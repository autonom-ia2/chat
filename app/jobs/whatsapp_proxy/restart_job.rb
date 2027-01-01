# Reinicia uma vez a sessão presa fora do ar com o IP respondendo (#4278, WhatsappProxy::StuckNumbers). O login fica no motor:
# reiniciar não pede QR Code a quem ainda tem login. É o mesmo efeito que a troca de IP já tem numa sessão fora do ar.
# Entre a decisão e este job passam minutos: a sessão é relida, e só continua se ainda estiver fora, com login e sem bloqueio.
# A trava é a mesma da troca de IP e da pausa do Híbrido: ocupada, alguém já está mexendo nela.
class WhatsappProxy::RestartJob < ApplicationJob
  queue_as :low

  def perform(session_name)
    WhatsappProxy::SessionLock.with(session_name) { restart(session_name) }
  rescue Waha::Client::Error => e
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} não reiniciou (#{e.class})")
  end

  private

  def restart(session_name)
    owner = WhatsappProxy::SessionOwner.find(session_name)
    return if owner.nil? || WhatsappProxy::Hold.paused?(session_name) || WhatsappProxy::StuckNumbers.leave_alone?(owner.inbox_id)

    client = Waha::Client.new
    status = client.get_session(session_name, timeout: WhatsappProxy::SessionUpdater::READ_TIMEOUT).to_h['status']
    return unless WhatsappProxy::StuckNumbers::OFF.include?(status)

    client.restart_session(session_name)
    Rails.logger.info("[whatsapp_proxy] session=#{session_name} reiniciada: fora do ar com o IP respondendo")
  end
end
