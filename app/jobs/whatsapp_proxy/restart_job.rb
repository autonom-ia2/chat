# Reinicia uma vez a sessão presa fora do ar com o IP respondendo (#4278, WhatsappProxy::StuckNumbers). O login fica no motor:
# reiniciar não pede QR Code a quem ainda tem login. É o mesmo efeito que a troca de IP já tem numa sessão fora do ar.
# Entre a decisão e este job passam minutos: a sessão é relida, e só continua se ainda estiver fora, com login e sem bloqueio.
# A trava é a mesma da troca de IP e da pausa do Híbrido: ocupada, alguém já está mexendo nela.
# Um por queda (WhatsappProxy::Health): o que impede o comando de sair (trava, motor sem resposta, Redis fora) não gasta a vez, e a
# rodada seguinte agenda outro. Depois do comando, a vez está gasta, mesmo sem resposta: repetir às cegas derrubaria a sessão que
# está voltando.
class WhatsappProxy::RestartJob < ApplicationJob
  queue_as :low

  def perform(session_name)
    WhatsappProxy::SessionLock.with(session_name) { restart(session_name) }
  rescue Waha::Client::Error, Redis::BaseError => e
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} não reiniciou (#{e.class})")
  ensure
    WhatsappProxy::Health.release_restart!(session_name)
  end

  private

  def restart(session_name)
    owner = WhatsappProxy::SessionOwner.find(session_name)
    return if owner.nil? || WhatsappProxy::StuckNumbers.leave_alone?(session_name, owner.inbox_id)

    client = Waha::Client.new
    status = client.get_session(session_name, timeout: WhatsappProxy::SessionUpdater::READ_TIMEOUT).to_h['status']
    return unless WhatsappProxy::StuckNumbers::OFF.include?(status) && WhatsappProxy::Health.confirm_restart!(session_name)

    client.restart_session(session_name)
    Rails.logger.info("[whatsapp_proxy] session=#{session_name} reiniciada: fora do ar com o IP respondendo")
  end
end
