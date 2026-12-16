# #3419 — por que a sessão de uma caixa WAHA comum foi a FAILED, lido do evento `session.status` do motor (c2y-rich-10 em diante,
# `C2Y_FAILED_EVENTS`). O GET da sessão não traz o motivo, só o evento. Com o motor de antes, ele não vem, e nada muda.
#
# - TemporaryBan: o WhatsApp bloqueou o número. `code` diz por quê (TempBanReason do whatsmeow), `expireSeconds` quanto falta.
# - ConnectFailure 402: bloqueio, sem prazo. 401, 403 e 406: o login acabou, e o caminho é o QR Code de sempre (sem motivo).
# - ClientOutdated, StreamReplaced, CATRefreshError e as outras falhas de conexão: problema do nosso lado, que QR Code não resolve.
#   ClientOutdated é a biblioteca do motor desatualizada, não o WhatsApp do celular.
# - LoggedOut e qualquer outro evento: sem motivo.
# O motor manda o motivo saneado (`event`, `code`, `expireSeconds`, `reason`). O formato bruto do whatsmeow também é lido.
module Waha::Conexoes::MotivoDaQueda
  BLOQUEADO = 'banned'.freeze
  NOSSO_LADO = 'engine_issue'.freeze
  CAUSAS = { 101 => 'too_many_people', 102 => 'blocked_by_users', 103 => 'too_many_groups', 104 => 'same_message',
             106 => 'broadcast_list' }.freeze
  DO_MOTOR = %w[ClientOutdated StreamReplaced CATRefreshError].freeze
  BLOQUEIO_SEM_PRAZO = 402
  LOGIN_PERDIDO = [401, 403, 406].freeze
  NANOSSEGUNDOS = 1_000_000_000

  module_function

  # { motivo:, ate:, causa: }, ou nil quando não há motivo a mostrar.
  def ler(reason, recebido_em: Time.current)
    return unless reason.is_a?(Hash)

    case reason['event']
    when 'TemporaryBan' then bloqueio(reason, recebido_em)
    when 'ConnectFailure' then falha_de_conexao(numero(reason, 'reason', 'Reason'))
    when *DO_MOTOR then { motivo: NOSSO_LADO }
    end
  end

  # O celular desconectou a sessão: só um QR Code novo resolve (#3923).
  def login_perdido?(reason)
    return false unless reason.is_a?(Hash)
    return true if reason['event'] == 'LoggedOut'

    reason['event'] == 'ConnectFailure' && LOGIN_PERDIDO.include?(numero(reason, 'reason', 'Reason'))
  end

  def bloqueio(reason, recebido_em)
    segundos = numero(reason, 'expireSeconds') || numero(reason, 'Expire')&.fdiv(NANOSSEGUNDOS)
    ate = recebido_em + segundos.round.seconds if segundos&.positive?
    { motivo: BLOQUEADO, ate: ate, causa: CAUSAS[numero(reason, 'code', 'Code')] }
  end

  def falha_de_conexao(codigo)
    return if LOGIN_PERDIDO.include?(codigo)

    { motivo: codigo == BLOQUEIO_SEM_PRAZO ? BLOQUEADO : NOSSO_LADO }
  end

  def numero(reason, *chaves)
    chaves.map { |chave| reason[chave] }.find { |valor| valor.is_a?(Numeric) }
  end
end
