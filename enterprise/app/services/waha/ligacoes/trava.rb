# Travas curtas no Redis para o Ligar (#3509): duas abas do mesmo atendente, ou dois atendentes no limite do dia da
# caixa, não passam juntos pela conferência e pela criação. A trava some sozinha (`segundos`) se o processo morrer, e
# só quem a pegou a solta.
module Waha::Ligacoes::Trava
  OCUPADA = :ocupada
  # A trava curta (conferir e reservar) espera um pouco pela outra: as duas duram milissegundos.
  TENTATIVAS = 20
  INTERVALO = 0.05

  module_function

  # Roda o bloco com a trava; devolve OCUPADA sem rodar quando outro já a tem.
  def tentar(chave, segundos)
    dono = SecureRandom.uuid
    return OCUPADA unless ::Redis::Alfred.set(chave, dono, nx: true, ex: segundos)

    begin
      yield
    ensure
      ::Redis::Alfred.delete_if_equals(chave, dono)
    end
  end

  # Espera a vez (até ~1 s) e roda o bloco; devolve OCUPADA se não chegou a vez.
  def esperar(chave, segundos: 5)
    TENTATIVAS.times do
      resultado = tentar(chave, segundos) { return yield }
      return resultado unless resultado == OCUPADA

      sleep INTERVALO
    end
    OCUPADA
  end
end
