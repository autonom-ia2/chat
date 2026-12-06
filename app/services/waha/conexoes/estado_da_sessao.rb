# #3419 — o evento `session.status` de uma caixa WAHA comum, que chega pelo webhook global do motor (Webhooks::WahaStatusController).
# Aqui só entra o porquê da queda, na linha aberta da caixa (Waha::Conexao). Se a caixa caiu ou voltou, quem diz continua sendo a
# rotina de 10 minutos e as telas de conexão.
# - FAILED com motivo: grava e agenda a volta sozinha (Waha::Conexoes::VoltaSozinhaJob).
# - FAILED sem motivo (login perdido) e SCAN_QR_CODE: apaga o que havia, e a tela mostra o QR Code. A exceção é quem gerencia já ter
#   escolhido ler um QR Code na caixa bloqueada: aí o QR Code (e a falha dele, quando vence) é desse caminho, e o bloqueio continua.
# - WORKING: a caixa voltou, com o mesmo número ou com outro. O motivo sai.
class Waha::Conexoes::EstadoDaSessao
  MotivoDaQueda = Waha::Conexoes::MotivoDaQueda

  def initialize(inbox)
    @inbox = inbox
  end

  def aplicar!(status, reason, recebido_em: Time.current)
    case status
    when 'WORKING' then conexao_aberta&.sem_motivo!
    when 'FAILED' then falhou!(MotivoDaQueda.ler(reason, recebido_em: recebido_em))
    when 'SCAN_QR_CODE' then pede_qr_code!
    else return
    end
    Waha::Conexao.esquecer_estado(@inbox.id)
  end

  private

  def falhou!(lido)
    return pede_qr_code! unless lido

    conexao = Waha::Conexao.aberta_da(@inbox)
    mudou = novo?(conexao, lido)
    conexao.update!(motivo: lido[:motivo], motivo_ate: lido[:ate], motivo_causa: lido[:causa], outro_numero_em: nil)
    return unless mudou

    # Sem canal de alerta para a equipe: o motivo fica no log, com a caixa.
    Rails.logger.error("[waha][motivo] inbox=#{@inbox.id} motivo=#{lido[:motivo]} ate=#{lido[:ate]&.iso8601}")
    Waha::Conexoes::VoltaSozinhaJob.agendar(conexao)
  end

  # O motor repete o mesmo motivo a cada tentativa de religar: só um motivo novo, um prazo novo ou um login novo (lido depois de
  # escolher o QR Code, que parou a fila anterior) começa outra fila de tentativas.
  def novo?(conexao, lido)
    conexao.motivo != lido[:motivo] || conexao.motivo_ate&.to_i != lido[:ate]&.to_i || conexao.outro_numero_em.present?
  end

  def pede_qr_code!
    conexao = conexao_aberta
    conexao.sem_motivo! if conexao && conexao.outro_numero_em.nil?
  end

  def conexao_aberta
    Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)
  end
end
