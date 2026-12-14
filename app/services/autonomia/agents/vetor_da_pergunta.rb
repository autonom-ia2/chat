# #2850 (Refs #1431) — o vetor da pergunta, com prazo. O embedding da pergunta trava o turno do cliente enquanto espera:
# cada tentativa tem o prazo curto do EmbeddingService (sem as repetições do RubyLLM) e, numa falha passageira (prazo,
# conexão, provedor fora, limite de taxa), há no máximo uma nova tentativa, e só se ela couber inteira no orçamento.
#
# Sem vetor, toda falha deixa uma linha de log com o motivo, as tentativas, o tempo e o caminho que a busca segue. Com
# `so_palavra_sem_vetor`, devolve nil e a busca segue só pela palavra; sem ele, a falha sobe (o `retrieve` degrada para
# [] como sempre; o placar a vê). A falha que não passa (chave errada, por exemplo) sobe direto, sem nova tentativa.
#
# Telemetria: um contador por dia, conta, motivo e caminho no Redis (o log de produção some), guardado GUARDA.
class Autonomia::Agents::VetorDaPergunta
  MAX_TENTATIVAS = 2
  GUARDA = 30.days

  def self.agora
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # Cabe mais uma tentativa inteira no orçamento contado desde `inicio`? #3590: as buscas do mesmo turno (a mensagem e a
  # reescrita) dividem um orçamento só.
  def self.cabe_no_orcamento?(inicio)
    agora - inicio + Autonomia::Agents::Config::PRAZO_DO_EMBEDDING_S <= Autonomia::Agents::Config::ORCAMENTO_DO_EMBEDDING_S
  end

  def self.chave(account_id, motivo, segue, dia = Date.current)
    "autonomia:retriever:sem_vetor:#{dia.iso8601}:#{account_id}:#{motivo}:#{segue}"
  end

  # `contar:` — false no placar, para a medição não se misturar ao tráfego dos clientes no contador.
  def initialize(servico, agent:, contar: true)
    @servico = servico
    @agent = agent
    @contar = contar
  end

  # -> Array<Float> ([] para pergunta vazia), ou nil quando a busca segue só pela palavra.
  # `inicio`: de quando conta o orçamento (#3590: o da 1ª busca do turno). nil: agora.
  def calcular(query, so_palavra_sem_vetor:, inicio: nil)
    inicio ||= self.class.agora
    tentativas = 0
    begin
      tentativas += 1
      @servico.embed(query)
    rescue Autonomia::Agents::EmbeddingService::Passageira => e
      retry if cabe_outra_tentativa?(tentativas, inicio)

      sem_vetor(e, tentativas, inicio, so_palavra_sem_vetor)
    end
  end

  private

  def cabe_outra_tentativa?(tentativas, inicio)
    tentativas < MAX_TENTATIVAS && self.class.cabe_no_orcamento?(inicio)
  end

  def sem_vetor(erro, tentativas, inicio, so_palavra_sem_vetor)
    segue = so_palavra_sem_vetor ? 'so_palavra' : 'sem_busca'
    Rails.logger.warn("[autonomia][retriever] embedding_falhou agent=#{@agent.id} motivo=#{erro.motivo} " \
                      "tentativas=#{tentativas} ms=#{((self.class.agora - inicio) * 1000).round} segue=#{segue}")
    contar(erro.motivo, segue) if @contar
    raise erro unless so_palavra_sem_vetor

    nil
  end

  def contar(motivo, segue)
    chave = self.class.chave(@agent.account_id, motivo, segue)
    Redis::Alfred.incr(chave)
    Redis::Alfred.expire(chave, GUARDA.to_i)
  rescue Redis::BaseError, ConnectionPool::TimeoutError => e
    Rails.logger.warn("[autonomia][retriever] telemetria_falhou agent=#{@agent.id} #{e.class}")
  end
end
