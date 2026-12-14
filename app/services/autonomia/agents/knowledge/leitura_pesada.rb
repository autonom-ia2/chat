# #3540 — quantas leituras de arquivo correm ao mesmo tempo na instalação. A leitura do arquivo (extração, trechos e
# vetores) é o pico de memória do worker, e o Sidekiq roda até 30 jobs de uma vez numa VPS com ~900 MB livres: sem este
# teto, poucos arquivos grandes enviados juntos derrubariam o worker. O site e o arquivo pequeno (até LEVE: a foto, a
# tabela de preços em texto) ficam de fora: o site é rede, não memória, e o pequeno não espera atrás de dois PDFs
# grandes. A vaga vence sozinha se o processo morrer sem devolvê-la. Quem não consegue vaga volta para a fila
# (ProcessJob#esperar_vaga).
module Autonomia::Agents::Knowledge::LeituraPesada
  RODANDO = 'autonomia:agents:leituras_de_arquivo'.freeze
  TRAVA = 'autonomia:agents:leituras_de_arquivo:trava'.freeze
  # Medido no M4 (RSS do processo): duas leituras de PDF de 1000 páginas ao mesmo tempo, 89 MB; dois Words lidos até os 5
  # milhões de caracteres, ver o PR do #3540.
  TOTAL = 2
  # Acima da leitura mais longa (o OCR para em 15 min, Pdf::PRAZO_OCR, e os vetores vêm depois).
  VALIDADE = 30.minutes
  SEM_VAGA = :sem_vaga
  LEVE = 5.megabytes

  module_function

  # O bloco roda numa vaga e a devolve no fim. Sem vaga, não roda e devolve SEM_VAGA.
  def na_vaga(source)
    return yield unless pesada?(source)

    vaga = "#{source.id}:#{SecureRandom.hex(4)}"
    return SEM_VAGA unless entrar(vaga)

    begin
      yield
    ensure
      Redis::Alfred.with { |redis| redis.zrem(RODANDO, vaga) }
    end
  end

  def pesada?(source)
    source.file.attached? && source.file.blob.byte_size > LEVE
  end

  def entrar(vaga)
    entrou = false
    Redis::LockManager.new.with_lock(TRAVA, 2) do
      agora = Time.current.to_f
      Redis::Alfred.zremrangebyscore(RODANDO, '-inf', agora)
      next if Redis::Alfred.zcard(RODANDO) >= TOTAL

      Redis::Alfred.zadd(RODANDO, agora + VALIDADE.to_i, vaga)
      entrou = true
    end
    entrou
  end
end
