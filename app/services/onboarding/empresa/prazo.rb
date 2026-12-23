# O relógio da descoberta da empresa (#4087): cada leitura recebe o menor entre o teto dela e o que sobra do total.
class Onboarding::Empresa::Prazo
  # Menos que isto não dá para uma chamada: a etapa é pulada.
  MINIMO = 0.3

  def self.agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def initialize(segundos)
    @inicio = self.class.agora
    @fim = @inicio + segundos
  end

  def sobra
    @fim - self.class.agora
  end

  def gasto_ms
    ((self.class.agora - @inicio) * 1000).round
  end

  # Um relógio menor, dentro deste.
  def parte(segundos)
    self.class.new([segundos, sobra].min)
  end

  # Roda o bloco com teto; nil quando o tempo acaba ou a leitura falha. O Timeout só envolve rede, nunca o banco, e vai
  # sem classe própria: assim nenhum `rescue` de dentro engole o fim do prazo de fora.
  def ate(teto)
    com(teto) { |segundos| Timeout.timeout(segundos) { yield segundos } }
  end

  # O mesmo para a leitura que respeita sozinha os segundos que recebe e pode tocar no banco: nada a corta no meio.
  def com(teto)
    segundos = [teto, sobra].min
    return if segundos < MINIMO

    yield segundos
  rescue StandardError => e
    Rails.logger.info("[onboarding][empresa] leitura sem resposta: #{e.class.name}")
    nil
  end

  # Lê vários ao mesmo tempo, na ordem pedida, sem os que falharam. O bloco recebe o item e chama `ate` ou `com`.
  def juntos(itens)
    esperar(itens.map { |item| em_paralelo { yield item } }).compact
  end

  # O executor devolve ao pool a conexão do banco que a leitura usou.
  def em_paralelo(&)
    Thread.new { Rails.application.executor.wrap(&) }
  end

  # O que não chegou até o fim do prazo vira nil (a resolução do DNS não tem teto próprio). A leitura atrasada acaba
  # sozinha, sem ninguém esperando por ela.
  def esperar(threads)
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      threads.map { |thread| thread.value if thread.join([sobra, 0].max) }
    end
  end
end
