# O pedido ao Guia que sobrevive ao processo que cuidava dele (#4083, 1.5).
#
# Um deploy derruba o worker no meio da resposta. O Sidekiq devolve o job à fila quando consegue; quando o processo morre
# de uma vez, o job some, e a pessoa ficava olhando "pensando" até o pedido vencer. Aqui o pedido em aberto fica
# anotado, com a pergunta, e o vigia (`PedidosVigiaJob`) o põe para andar de novo. A pessoa não faz nada.
#
# - A VEZ: quem responde segura uma chave que vence sozinha e é renovada enquanto o processo vive. É ela que impede o
#   mesmo pedido de andar duas vezes ao mesmo tempo, e é a falta dela que diz que ninguém está cuidando.
#   Quem a perdeu (ficou parado tempo demais) larga o pedido antes de mexer na conta: já há outro cuidando dele.
# - AS TENTATIVAS: um pedido que derruba o processo toda vez não volta para sempre. Esgotou, a tela avisa.
#
# Tudo no Redis, com a validade do pedido: é estado de minutos.
module Autonomia::Guide::Retomada
  ABERTOS = 'autonomia:guide:pedidos_abertos'.freeze
  # A vez vence neste tempo se ninguém a renovar; quem está vivo renova a cada batida.
  FOLEGO = 45
  BATIDA = 10
  # O worker que está saindo solta a vez um instante depois de o job voltar para a fila.
  ESPERAS_PELA_VEZ = 6
  ESPERA_PELA_VEZ = 0.5

  MAX_TENTATIVAS = 3
  # Até quando dá para recomeçar. Passa do trabalho mais longo (`Chat::MAX_SEGUNDOS`): a queda no fim dele ainda continua de
  # onde parou, e o que recomeça no último minuto termina antes de o pedido vencer (`Pedido::VALIDADE`).
  PRAZO = 20.minutes
  # O job que ainda não começou está na fila, ou no worker de antes do deploy, que não segura a vez: só depois deste
  # tempo ele conta como perdido.
  SEM_COMECAR = 5.minutes
  # Quem acabou de abrir ainda está a caminho do worker.
  RECENTE = 1.minute
  ENTRE_RETOMADAS = 90
  NA_THREAD = :autonomia_guia_vez

  module_function

  def guardar(id, pergunta)
    # No formato da fila: em JSON puro, o histórico voltaria com outras chaves, e o Guia não o leria.
    Redis::Alfred.set(chave(id, :pergunta), ActiveJob::Arguments.serialize([pergunta]).to_json, ex: validade)
    Redis::Alfred.zadd(ABERTOS, Time.current.to_f, id)
  end

  # Se não der agora, o vigia passa por ele, vê que terminou e o esquece: o fim do pedido não para por isso.
  def esquecer(id)
    Redis::Alfred.with { |redis| redis.zrem(ABERTOS, id) }
    %i[pergunta tentativas na_fila].each { |parte| Redis::Alfred.delete(chave(id, parte)) }
  rescue Redis::BaseError => e
    Rails.logger.warn("[autonomia][guide][retomada] esquecer pedido=#{id} #{e.class}")
  end

  # O vigia conhece este pedido, e ele ainda não terminou.
  def aberto?(id) = Redis::Alfred.zscore(ABERTOS, id).present?

  # Roda o bloco com o número da tentativa, se ninguém mais estiver cuidando deste pedido.
  def com_vez(id)
    anterior = Thread.current[NA_THREAD]
    dono = SecureRandom.hex
    return unless pegar_a_vez(id, dono)

    batimento = Concurrent::TimerTask.new(execution_interval: BATIDA) { renovar(id, dono) }
    batimento.execute
    Thread.current[NA_THREAD] = [id, dono]
    catch(:perdeu_a_vez) { yield contar_tentativa(id) }
  ensure
    Thread.current[NA_THREAD] = anterior
    batimento&.shutdown
    Redis::Alfred.delete_if_equals(chave(id, :vez), dono) if dono
  end

  # Chamado antes de cada ação na conta. Fora de um pedido (bateria, specs), não há vez. Com o Redis fora, o erro sobe e a
  # ação não roda: sem saber quem tem a vez, não se mexe na conta.
  # `throw`, e não exceção: ninguém no caminho pode tratar isto como erro da ferramenta e seguir adiante.
  def conferir_vez!
    id, dono = Thread.current[NA_THREAD]
    return if id.nil? || Redis::Alfred.get(chave(id, :vez)) == dono

    Rails.logger.warn("[autonomia][guide][retomada] perdeu a vez pedido=#{id}")
    throw :perdeu_a_vez
  end

  # Antes de gravar o desfecho. Com o Redis fora, segue: a resposta que já existe não se perde por isso.
  def conferir_vez_do_desfecho!
    conferir_vez!
  rescue Redis::BaseError
    nil
  end

  def da_tempo?(id, tentativa)
    aberto_em = Redis::Alfred.zscore(ABERTOS, id)
    tentativa <= MAX_TENTATIVAS && (aberto_em.nil? || aberto_em >= PRAZO.ago.to_f)
  end

  # O vigia: cada pedido em aberto que ninguém está cuidando volta para a fila. Quem decide se ainda dá tempo, ou se é
  # hora de avisar a pessoa, é o `ChatJob`.
  def retomar_perdidos
    Redis::Alfred.zrangebyscore(ABERTOS, '-inf', RECENTE.ago.to_f).each do |id|
      retomar(id) if perdido?(id)
    end
  end

  def retomar(id)
    bruto = Redis::Alfred.get(chave(id, :pergunta))
    return vencido(id) if bruto.blank?
    return unless Redis::Alfred.set(chave(id, :retomado), 1, nx: true, ex: ENTRE_RETOMADAS)

    Rails.logger.info("[autonomia][guide][retomada] pedido=#{id}")
    ::Autonomia::Guide::ChatJob.perform_later(id, *ActiveJob::Arguments.deserialize(JSON.parse(bruto)))
    entrou_na_fila(id)
  end

  def entrou_na_fila(id) = Redis::Alfred.set(chave(id, :na_fila), 1, ex: validade)

  # A pessoa mandou a mesma pergunta de novo. Se o servidor caiu entre guardá-la e pô-la na fila, ela anda agora, sem
  # esperar o vigia.
  # -> se o vigia conhece este pedido e ainda tem a pergunta.
  def adiantar(id)
    return false unless aberto?(id) && Redis::Alfred.exists?(chave(id, :pergunta))

    retomar(id) unless Redis::Alfred.exists?(chave(id, :na_fila))
    true
  end

  # O pedido venceu sem ninguém responder: a conversa reaberta mostra o "Tentar de novo", e não uma espera sem fim.
  def vencido(id)
    turno = ::Autonomia::Guide::Turno.find_by(pedido_id: id)
    if turno&.pendente?
      I18n.with_locale(turno.conversa.account.locale) do
        ::Autonomia::Guide::Turno.falhar(id, ::Autonomia::Guide::Registro.new.diagnostico(erro: 'pedido_vencido'))
      end
    end
    esquecer(id)
  end

  def perdido?(id)
    return false if Redis::Alfred.exists?(chave(id, :vez))

    Redis::Alfred.exists?(chave(id, :tentativas)) || Redis::Alfred.zscore(ABERTOS, id).to_f < SEM_COMECAR.ago.to_f
  end

  # Só a própria vez: quem ficou parado e a perdeu não pode segurar a de quem assumiu.
  def renovar(id, dono)
    vez = chave(id, :vez)
    Redis::Alfred.with do |redis|
      redis.watch(vez) do
        next redis.unwatch unless redis.get(vez) == dono

        redis.multi { |transacao| transacao.expire(vez, FOLEGO) }
      end
    end
  end

  def pegar_a_vez(id, dono)
    ESPERAS_PELA_VEZ.times do |espera|
      sleep(ESPERA_PELA_VEZ) if espera.positive?
      return true if Redis::Alfred.set(chave(id, :vez), dono, nx: true, ex: FOLEGO)
    end
    false
  end

  def contar_tentativa(id)
    tentativa = Redis::Alfred.incr(chave(id, :tentativas))
    Redis::Alfred.expire(chave(id, :tentativas), validade)
    tentativa
  end

  def chave(id, parte) = "#{::Autonomia::Guide::Pedido::PREFIXO}#{id}:#{parte}"

  def validade = ::Autonomia::Guide::Pedido::VALIDADE.to_i
end
