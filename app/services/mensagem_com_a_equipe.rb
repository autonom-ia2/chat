# A mensagem do cliente que aparece e avisa a equipe, mas não recebe resposta automática (robô, saudação, fora do
# horário): o e-mail que chegou com mais de 24 h (#3794, D14) e a que veio por lista de transmissão (#4265).
module MensagemComAEquipe
  def self.marcada?(message)
    Imap::EmailAtrasado.marcado?(message) || Waha::ListaDeTransmissao.com_a_equipe?(message)
  end
end
