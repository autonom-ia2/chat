# #3419 — o evento `session.status` de uma caixa WAHA comum, que chega pelo webhook global do motor (Webhooks::WahaStatusController).
# Aqui só entra o porquê da queda, na linha aberta da caixa (Waha::Conexao). Se a caixa caiu ou voltou, quem diz continua sendo a
# rotina de 10 minutos e as telas de conexão.
# - FAILED com motivo: grava e agenda a volta sozinha (Waha::Conexoes::VoltaSozinhaJob).
# - FAILED com motivo de login perdido e SCAN_QR_CODE: apaga o que havia, e a tela mostra o QR Code. A exceção é quem gerencia já ter
#   escolhido ler um QR Code na caixa bloqueada: aí o QR Code (e a falha dele, quando vence) é desse caminho, e o bloqueio continua.
# - FAILED sem motivo nenhum (#3449): problema nosso numa caixa que tinha login; QR Code numa sessão sem login (ver `sem_motivo_nenhum`).
# - WORKING: a caixa voltou, com o mesmo número ou com outro. O motivo sai.
class Waha::Conexoes::EstadoDaSessao
  MotivoDaQueda = Waha::Conexoes::MotivoDaQueda
  # A sessão da caixa está sem login desde o último QR Code pedido ou login perdido. Só a caixa que volta (WORKING) apaga.
  SEM_LOGIN = 'waha_status:sem_login'.freeze
  SEM_LOGIN_TTL = 30.days

  # A caixa tem login: o motor disse WORKING, pelo evento ou na conferência de 10 minutos (que cobre o evento que não chegou).
  def self.com_login!(inbox_id)
    ::Redis::Alfred.delete("#{SEM_LOGIN}:#{inbox_id}")
  end

  def self.sem_login!(inbox_id)
    ::Redis::Alfred.setex("#{SEM_LOGIN}:#{inbox_id}", 1, SEM_LOGIN_TTL)
  end

  # O status da conexão do Híbrido. Os outros (`failed`, `connecting`) não dizem nada sozinhos: o login fica como estava.
  def self.login_do_hibrido!(inbox_id, status)
    com_login!(inbox_id) if status == 'connected'
    sem_login!(inbox_id) if status == 'awaiting_scan'
  rescue Redis::BaseError => e
    # O aviso da queda, que vem depois, não pode se perder por causa desta marca.
    Rails.logger.warn("[waha][sem_login] inbox=#{inbox_id} não gravado #{e.class}")
  end

  # O celular foi desconectado e só um QR Code resolve. Também vale para a caixa do Híbrido (WhatsappHybrid::WebhookEventJob), e é o
  # que diz à troca de IP que a queda não é do IP (WhatsappProxy::Triage, #3923). Redis fora: não se sabe, e o resto da queda segue.
  def self.sem_login?(inbox_id)
    ::Redis::Alfred.exists?("#{SEM_LOGIN}:#{inbox_id}")
  rescue Redis::BaseError
    false
  end

  def initialize(inbox)
    @inbox = inbox
  end

  def aplicar!(status, reason, recebido_em: Time.current)
    case status
    when 'WORKING' then voltou!
    when 'FAILED' then falhou!(reason.nil? ? sem_motivo_nenhum : MotivoDaQueda.ler(reason, recebido_em: recebido_em))
    when 'SCAN_QR_CODE' then pede_qr_code!
    else return
    end
    Waha::Conexao.esquecer_estado(@inbox.id)
  end

  private

  def voltou!
    self.class.com_login!(@inbox.id)
    conexao_aberta&.sem_motivo!
  end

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

  # Com `C2Y_FAILED_EVENTS` (c2y-rich-11), todo login perdido chega com motivo (LoggedOut, ConnectFailure 401/403/406). O FAILED sem
  # motivo nenhum é o motor que não conseguiu iniciar a sessão (sem internet, por exemplo) ou o QR Code que venceu sem ser lido.
  # Numa caixa que já esteve conectada, com login e sem QR Code de outro número em curso, é problema nosso: a volta sozinha religa a
  # sessão. Se o login tiver acabado mesmo, a sessão religada pede QR Code (SCAN_QR_CODE), e a tela volta a ele.
  def sem_motivo_nenhum
    conexao = conexao_aberta
    return unless conexao&.conectada_em && conexao.outro_numero_em.nil? && !self.class.sem_login?(@inbox.id)

    { motivo: MotivoDaQueda::NOSSO_LADO }
  end

  # O motor repete o mesmo motivo a cada tentativa de religar: só um motivo novo, um prazo novo ou um login novo (lido depois de
  # escolher o QR Code, que parou a fila anterior) começa outra fila de tentativas.
  def novo?(conexao, lido)
    conexao.motivo != lido[:motivo] || conexao.motivo_ate&.to_i != lido[:ate]&.to_i || conexao.outro_numero_em.present?
  end

  def pede_qr_code!
    self.class.sem_login!(@inbox.id)
    conexao = conexao_aberta
    conexao.sem_motivo! if conexao && conexao.outro_numero_em.nil?
  end

  def conexao_aberta
    Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)
  end
end
