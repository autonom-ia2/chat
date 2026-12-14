# O sinal de que a ponte de voz ainda cuida de uma ligação da agente de IA (#3606 V8). A Ponte renova a cada A_CADA
# segundos enquanto a ligação está em curso e apaga no fim. Se o processo morre (sem o `ensure` da Ponte), o sinal vence
# em VALE segundos e a varredura (SemPonte) encerra a ligação, para o cliente não ficar numa linha muda.
module Waha::Ligacoes::Ia::SinalDeVida
  A_CADA = 5
  VALE = 20

  module_function

  def renovar(call_id)
    Redis::Alfred.setex(chave(call_id), 1, VALE)
  end

  def apagar(call_id)
    Redis::Alfred.delete(chave(call_id))
  end

  def vivo?(call_id)
    Redis::Alfred.exists?(chave(call_id))
  end

  def chave(call_id)
    "voz:ligacao:viva:#{call_id}"
  end
end
