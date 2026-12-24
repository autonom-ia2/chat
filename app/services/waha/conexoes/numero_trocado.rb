# A caixa em que quem gerencia conectou outro número de propósito (#3326): o nome da sessão continua com o antigo, então não dá
# mais para dizer qual é o celular certo, e o membro não reconecta (Waha::Conexoes::RegraDoMembro). Quem escreve é quem vê a
# caixa conectada: a rotina de 10 minutos e a tela de conexão.
module Waha::Conexoes::NumeroTrocado
  # Renovado a cada conferência com a caixa conectada. Precisa durar enquanto ela estiver fora.
  VALIDADE = 180.days

  module_function

  def registrar!(inbox_id, dono, sessao)
    mesmo = Waha::Conexoes::Numero.mesmo?(dono, sessao)
    ::Redis::Alfred.setex(chave(inbox_id), Waha::Conexoes::Numero.do_celular(dono), VALIDADE.to_i) if mesmo == false
    ::Redis::Alfred.delete(chave(inbox_id)) if mesmo
    mesmo == false
  end

  def trocado?(inbox_id)
    numero(inbox_id).present?
  end

  # O número que está conectado agora no lugar do antigo (#4010), ou nil. O que foi guardado antes da #4010 é só "1", e a próxima
  # conferência o troca pelo número.
  def numero(inbox_id)
    ::Redis::Alfred.get(chave(inbox_id))
  end

  def chave(inbox_id)
    "waha:conexoes:numero_trocado:#{inbox_id}"
  end
end
