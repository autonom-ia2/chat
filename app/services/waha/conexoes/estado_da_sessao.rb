# #3419 — o evento `session.status` de uma caixa WAHA comum, que chega pelo webhook global do motor (Webhooks::WahaStatusController).
# Aqui só entra o porquê da queda, na linha aberta da caixa (Waha::Conexao). Se a caixa caiu ou voltou, quem diz continua sendo a
# rotina de 10 minutos e as telas de conexão.
# - FAILED com motivo: grava, e no bloqueio agenda a volta para o fim do prazo (Waha::Conexoes::FimDoBloqueioJob).
# - FAILED sem motivo (login perdido): apaga o que havia, e a tela mostra o QR Code.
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
    else return
    end
    Waha::Conexao.esquecer_estado(@inbox.id)
  end

  private

  def falhou!(lido)
    return conexao_aberta&.sem_motivo! unless lido

    conexao = Waha::Conexao.aberta_da(@inbox)
    conexao.update!(motivo: lido[:motivo], motivo_ate: lido[:ate], motivo_causa: lido[:causa], outro_numero_em: nil)
    # Sem canal de alerta para a equipe: o problema do nosso lado fica no log, com a caixa e o evento.
    Rails.logger.error("[waha][motivo] inbox=#{@inbox.id} motivo=#{lido[:motivo]} ate=#{lido[:ate]&.iso8601}")
    Waha::Conexoes::FimDoBloqueioJob.agendar(conexao) if lido[:motivo] == MotivoDaQueda::BLOQUEADO
  end

  def conexao_aberta
    Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)
  end
end
