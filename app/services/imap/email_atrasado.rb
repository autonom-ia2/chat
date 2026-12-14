# #3794 (D14, decisão do Rodrigo em 12/12/2026) — o e-mail que chega mais de 24 h depois de enviado (a leitura voltou
# de uma queda, ou o primeiro dia de uma caixa nova) entra na conversa sem resposta automática da IA, e a conversa fica
# aberta para a equipe. Responder agora a um e-mail de dias atrás soaria fora de hora; a equipe decide.
module Imap::EmailAtrasado
  LIMITE = 24.hours
  MARCA = 'entrou_atrasado'.freeze

  module_function

  def atrasado?(mail)
    enviado_em = mail.date
    enviado_em.present? && enviado_em < LIMITE.ago
  end

  def marcado?(message)
    message.content_attributes.to_h[MARCA].present?
  end
end
