# #3419 — a caixa que caiu por um motivo que QR Code não resolve volta sozinha: o login continua no motor, então reiniciar a sessão
# basta. No bloqueio do WhatsApp, a primeira tentativa é logo depois do prazo; sem prazo, ou no problema do nosso lado, de tempos
# em tempos. Se ainda não voltou, tenta de novo (de hora em hora; sem prazo, a cada 6 horas) e, depois de uma semana, uma vez por
# dia, sem parar: a tela continua dizendo que a caixa volta sozinha. Para quando a caixa voltou, quando o motivo mudou (outro
# bloqueio traz outro prazo e outro agendamento) e quando quem gerencia escolheu ler um QR Code, que descartou o login.
class Waha::Conexoes::VoltaSozinhaJob < ApplicationJob
  queue_as :low

  FOLGA = 2.minutes
  DE_NOVO = 1.hour
  SEM_PRAZO = 6.hours
  DEPOIS_DE = 7.days
  UMA_VEZ_POR_DIA = 1.day
  FALHOU = 'FAILED'.freeze

  def self.agendar(conexao, desde: Time.current)
    espera = conexao.motivo_ate ? [conexao.motivo_ate + FOLGA, FOLGA.from_now].max : intervalo(conexao).from_now
    set(wait_until: espera).perform_later(conexao.id, conexao.motivo, conexao.motivo_ate&.to_i, desde.to_i)
  end

  def self.intervalo(conexao)
    sem_prazo = conexao.motivo == Waha::Conexoes::MotivoDaQueda::BLOQUEADO && conexao.motivo_ate.nil?
    sem_prazo ? SEM_PRAZO : DE_NOVO
  end

  def perform(conexao_id, motivo, ate, desde)
    conexao = Waha::Conexao.find_by(id: conexao_id)
    return unless esperando?(conexao, motivo, ate)

    religar!(conexao)
    de_novo(conexao, desde)
  end

  private

  def esperando?(conexao, motivo, ate)
    conexao.present? && conexao.voltou_em.nil? && conexao.motivo.present? && conexao.motivo == motivo &&
      conexao.outro_numero_em.nil? && conexao.motivo_ate&.to_i == ate
  end

  # Só a sessão parada pela falha é reiniciada: qualquer outro estado já é alguém mexendo nela.
  def religar!(conexao)
    client = Waha::Client.new
    sessao = conexao.inbox.channel.additional_attributes.to_h['session']
    client.restart_session(sessao) if client.get_session(sessao).to_h['status'] == FALHOU
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha][volta_sozinha] inbox=#{conexao.inbox_id}: #{e.class}")
  end

  def de_novo(conexao, desde)
    espera = Time.zone.at(desde) < DEPOIS_DE.ago ? UMA_VEZ_POR_DIA : self.class.intervalo(conexao)
    self.class.set(wait: espera).perform_later(conexao.id, conexao.motivo, conexao.motivo_ate&.to_i, desde)
  end
end
