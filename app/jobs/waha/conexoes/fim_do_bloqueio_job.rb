# #3419 — o fim do bloqueio que o WhatsApp pôs no número da caixa. O login continua no motor, então reiniciar a sessão basta: a
# caixa volta sozinha, sem QR Code. Se ainda não voltou, tenta de novo de hora em hora (sem prazo, a cada 6 horas), por até uma
# semana. Para quando a caixa voltou, quando o motivo mudou (outro bloqueio traz outro prazo e outro agendamento) e quando quem
# gerencia escolheu outro número, que descartou o login do bloqueado.
class Waha::Conexoes::FimDoBloqueioJob < ApplicationJob
  queue_as :low

  FOLGA = 2.minutes
  DE_NOVO = 1.hour
  SEM_PRAZO = 6.hours
  POR_ATE = 7.days
  FALHOU = 'FAILED'.freeze

  def self.agendar(conexao, desde: Time.current)
    espera = conexao.motivo_ate ? [conexao.motivo_ate + FOLGA, FOLGA.from_now].max : SEM_PRAZO.from_now
    set(wait_until: espera).perform_later(conexao.id, conexao.motivo_ate&.to_i, desde.to_i)
  end

  def perform(conexao_id, ate, desde)
    conexao = Waha::Conexao.find_by(id: conexao_id)
    return unless esperando?(conexao, ate)

    religar!(conexao)
    de_novo(conexao, desde)
  end

  private

  def esperando?(conexao, ate)
    conexao.present? && conexao.voltou_em.nil? && conexao.motivo == Waha::Conexoes::MotivoDaQueda::BLOQUEADO &&
      conexao.outro_numero_em.nil? && conexao.motivo_ate&.to_i == ate
  end

  # Só a sessão parada pela falha é reiniciada: qualquer outro estado já é alguém mexendo nela.
  def religar!(conexao)
    client = Waha::Client.new
    sessao = conexao.inbox.channel.additional_attributes.to_h['session']
    client.restart_session(sessao) if client.get_session(sessao).to_h['status'] == FALHOU
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha][fim_do_bloqueio] inbox=#{conexao.inbox_id}: #{e.class}")
  end

  def de_novo(conexao, desde)
    return if Time.zone.at(desde) < POR_ATE.ago

    self.class.set(wait: conexao.motivo_ate ? DE_NOVO : SEM_PRAZO).perform_later(conexao.id, conexao.motivo_ate&.to_i, desde)
  end
end
