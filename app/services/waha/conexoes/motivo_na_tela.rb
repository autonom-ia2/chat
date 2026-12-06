# #3419 — o que as telas de conexão e a faixa da lista mostram quando a caixa caiu por um motivo que QR Code não resolve
# (Waha::Conexao#motivo_vigente): `banned`, com o fim do bloqueio e o porquê, ou `engine_issue`. Vale enquanto a caixa não está
# conectada. A exceção é quem gerencia ter escolhido ler um QR Code na caixa bloqueada: aí a tela segue o QR Code.
module Waha::Conexoes::MotivoNaTela
  # O tempo de ler um QR Code, com folga: depois disso, a tela volta a explicar o bloqueio.
  LENDO = 15.minutes
  COM_QR = %w[awaiting_scan connecting].freeze
  # Com qual celular quem gerencia vai ler: o de outro número, ou o do próprio número bloqueado, depois de desistir do outro.
  OUTRO = 'outro'.freeze
  MESMO = 'mesmo'.freeze

  module_function

  # `status`: o que a tela mostraria sem o motivo. Devolve os campos que o trocam, ou {}.
  def campos(inbox, status)
    return {} if status == 'connected'

    conexao = Waha::Conexao.abertas.find_by(inbox_id: inbox.id)
    motivo = conexao&.motivo_vigente
    return {} if motivo.nil? || (COM_QR.include?(status) && lendo(inbox.id))

    { status: motivo, connected: false, qr: nil }.merge(motivo == Waha::Conexoes::MotivoDaQueda::BLOQUEADO ? bloqueio(conexao) : {})
  end

  # Quem gerencia vai ler um QR Code na caixa bloqueada (OUTRO ou MESMO). O login do bloqueado é descartado (Waha::Conexoes::PorQuemGerencia
  # gera o QR Code novo), então ele não volta sozinho no fim do prazo. Devolve como desfazer, para quando o motor recusa o pedido.
  def escolher!(inbox, escolha)
    conexao = Waha::Conexao.abertas.find_by(inbox_id: inbox.id)
    return unless conexao&.motivo_vigente == Waha::Conexoes::MotivoDaQueda::BLOQUEADO

    antes = conexao.outro_numero_em
    conexao.update!(outro_numero_em: antes || Time.current)
    ::Redis::Alfred.setex(chave(inbox.id), escolha, LENDO.to_i)
    lambda do
      conexao.update!(outro_numero_em: antes)
      ::Redis::Alfred.delete(chave(inbox.id))
    end
  end

  # Desistiu antes de ler: a tela volta a explicar o bloqueio, agora dizendo que o número não volta sozinho.
  def desistir_do_outro_numero!(inbox)
    ::Redis::Alfred.delete(chave(inbox.id))
    Waha::Conexao.esquecer_estado(inbox.id)
  end

  # OUTRO, MESMO ou nil.
  def lendo(inbox_id)
    ::Redis::Alfred.get(chave(inbox_id)).presence
  end

  def bloqueio(conexao)
    { banned_until: conexao.motivo_ate&.to_i, ban_cause: conexao.motivo_causa, number_released: conexao.outro_numero_em.present? }
  end

  def chave(inbox_id)
    "waha:conexoes:outro_numero:#{inbox_id}"
  end
end
