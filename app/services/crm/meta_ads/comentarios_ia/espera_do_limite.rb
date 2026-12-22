# IA cuida dos comentários (#4010): a fila de quem espera o limite de mensagens por hora da Meta. São 750 respostas privadas por
# hora em cada conta do Instagram ou Página
# (https://developers.facebook.com/docs/messenger-platform/overview/rate-limiting). Num post que viraliza, a pessoa 751 não é
# recusada: ela espera, e recebe na ordem em que comentou, até os 7 dias que a Meta aceita.
#
# Uma fila por caixa, porque o limite é da conta. No Redis, só ids e valores simples (Comentario#para_o_job), como nos argumentos
# dos jobs. O que a pessoa tem a ver com ela fica no banco: a linha `private_reply_waiting` (Registro::NA_FILA). Se o Redis se
# perder, ninguém recebe duas vezes, e o Painel mostra quem ficou de fora quando os 7 dias passam.
#
# O lugar de cada um (LUGARES) dura do `entrar!` ao `sair!`. Enquanto isso, o comentário está em um destes:
# - FILA: pronto para a vez, na ordem do comentário. `chamar` tira daqui os primeiros, até RAIAS ao mesmo tempo;
# - SAINDO: chamado, com prazo. Passado o prazo (o processo morreu, ou o job ainda não rodou), volta para a FILA;
# - DEPOIS: a Meta ou a IA não respondeu. Volta para a FILA passado ADIAMENTO, e os de trás passam;
# - PARADOS, por cuidado: pausado ou com a chave desligada. Volta quando o cuidado volta, ou quando os 7 dias passam.
#
# Limite de novo: `fechar!` para a caixa por PAUSA. Depois dela sai um só, para ver se a Meta voltou a aceitar (`abriu!`); só então
# voltam todas as raias. A IA escreve antes do envio, e assim não escreve em vão para várias pessoas. A varredura
# (EsperaDoLimiteVarreduraJob) recomeça as caixas paradas.
module Crm::MetaAds::ComentariosIa::EsperaDoLimite # rubocop:disable Metrics/ModuleLength
  POR_HORA = 750
  RAIAS = 5
  PAUSA = 10.minutes
  ADIAMENTO = 10.minutes
  ABERTA = 2.minutes
  # Bem acima do que um envio leva.
  PRAZO_DO_ENVIO = 5.minutes
  # Quanto a tela ainda mostra o resultado do "Tentar de novo" depois que ele acaba.
  RESULTADO = 1.day
  TRAVA = 5.seconds
  # Quantos voltam para a FILA de cada vez: a trava é curta.
  LOTE = 200
  PREFIXO = 'COMENTARIOS_IA_ESPERA'.freeze
  CAIXAS = "#{PREFIXO}::CAIXAS".freeze
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro

  # O que a tela recebe quando não há cuidado.
  NINGUEM = { waiting: 0, retrying: [], hours: 0, retried: 0, asked: [] }.freeze

  # Um lugar na fila. `de_novo`: foi o dono que pediu ("Tentar de novo", "Chamar no privado").
  Lugar = Struct.new(:comentario, :care_id, :decisao, :de_novo, keyword_init: true)

  module_function

  # Entrar de novo no mesmo lugar não muda nada: a ordem é a do comentário.
  def entrar!(comentario, care:, decisao:, de_novo: false)
    inbox_id = comentario.inbox_id
    id = comentario.comment_id.to_s
    lugar = { comentario: comentario.para_o_job, care_id: care.id, decisao: decisao, de_novo: de_novo }
    redis do |conn|
      return unless conn.hsetnx(chave('LUGARES', inbox_id), id, lugar.to_json)

      conn.sadd(chave(de_novo ? 'DE_NOVO' : 'ESPERAM', care.id), id)
      conn.sadd(CAIXAS, inbox_id.to_s)
      conn.zadd(chave('FILA', inbox_id), comentario.momento.to_f, id)
    end
    REGISTRO.gravar!(Crm::MetaAds::ComentariosIa::Cuidar.registrado(comentario, care), REGISTRO::NA_FILA)
    chamar(inbox_id)
  end

  def sair!(inbox_id, comment_id)
    id = comment_id.to_s
    lugar = lugar(inbox_id, id)
    redis do |conn|
      %w[FILA SAINDO DEPOIS].each { |nome| conn.zrem(chave(nome, inbox_id), id) }
      if lugar
        conn.zrem(chave('PARADOS', lugar.care_id), id)
        %w[DE_NOVO ESPERAM].each { |nome| conn.srem(chave(nome, lugar.care_id), id) }
      end
      conn.hdel(chave('LUGARES', inbox_id), id)
    end
  end

  def lugar(inbox_id, comment_id)
    dados = redis { |conn| conn.hget(chave('LUGARES', inbox_id), comment_id.to_s) }
    dados && ler(dados)
  end

  # Quem chega agora tem gente na frente? Quem está adiado ou parado não segura ninguém.
  def gente_na_vez?(inbox_id)
    redis { |conn| conn.zcard(chave('FILA', inbox_id)).positive? || conn.zcard(chave('SAINDO', inbox_id)).positive? }
  end

  def fechar!(inbox_id)
    redis do |conn|
      conn.set(chave('FECHADA', inbox_id), 1, ex: PAUSA.to_i)
      conn.del(chave('ABERTA', inbox_id))
    end
  end

  def abriu!(inbox_id)
    redis { |conn| conn.set(chave('ABERTA', inbox_id), 1, ex: ABERTA.to_i) }
  end

  # O job começou. false: outro job já cuida deste comentário, ou ele não está mais na vez. O prazo conta daqui, e não de quando o
  # job entrou na fila do Sidekiq, que pode estar atrasada.
  def comecar!(inbox_id, comment_id)
    id = comment_id.to_s
    redis do |conn|
      next false unless conn.set(chave('ENVIANDO', "#{inbox_id}::#{id}"), 1, nx: true, ex: PRAZO_DO_ENVIO.to_i)

      if conn.zscore(chave('SAINDO', inbox_id), id)
        conn.zadd(chave('SAINDO', inbox_id), PRAZO_DO_ENVIO.from_now.to_f, id)
        next true
      end
      conn.del(chave('ENVIANDO', "#{inbox_id}::#{id}"))
      false
    end
  end

  # O envio acabou, de qualquer jeito: a raia fica livre para o próximo.
  def terminou!(inbox_id, comment_id)
    redis do |conn|
      conn.zrem(chave('SAINDO', inbox_id), comment_id.to_s)
      conn.del(chave('ENVIANDO', "#{inbox_id}::#{comment_id}"))
    end
  end

  # O limite de novo: volta para o lugar dele.
  def devolver!(inbox_id, comment_id, lugar)
    redis { |conn| conn.zadd(chave('FILA', inbox_id), lugar.comentario.momento.to_f, comment_id.to_s) }
  end

  def adiar!(inbox_id, comment_id)
    redis { |conn| conn.zadd(chave('DEPOIS', inbox_id), ADIAMENTO.from_now.to_f, comment_id.to_s) }
  end

  def parar!(inbox_id, comment_id, lugar)
    redis do |conn|
      conn.sadd(chave('CUIDADOS_PARADOS', inbox_id), lugar.care_id.to_s)
      conn.zadd(chave('PARADOS', lugar.care_id), lugar.comentario.momento.to_f, comment_id.to_s)
    end
  end

  # Dois que acabam juntos disputam a trava, que dura milissegundos: quem perde tenta de novo, para nenhuma raia ficar parada.
  def chamar(inbox_id)
    escolhidos = []
    3.times do
      break if Redis::LockManager.new.with_lock(chave('TRAVA', inbox_id), TRAVA) { escolhidos = escolher(inbox_id) }

      sleep(0.1)
    end
    escolhidos.each { |comment_id| Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob.perform_later(inbox_id, comment_id) }
  end

  # As caixas com gente esperando. A que esvaziou sai da lista, e volta se alguém entrou nesse instante.
  def caixas
    ids = redis { |conn| conn.smembers(CAIXAS) }
    com_gente = ->(id) { redis { |conn| conn.hlen(chave('LUGARES', id)) }.positive? }
    ids.reject(&com_gente).each do |id|
      redis { |conn| conn.srem(CAIXAS, id) }
      redis { |conn| conn.sadd(CAIXAS, id) } if com_gente.call(id)
    end
    ids.select(&com_gente).map(&:to_i)
  end

  # Os cuidados que voltaram (ou foram apagados) devolvem a gente deles para a fila. Nos que continuam parados, só quem passou dos 7
  # dias, para o dono ver o porquê.
  def acordar_parados!(inbox_id)
    redis { |conn| conn.smembers(chave('CUIDADOS_PARADOS', inbox_id)) }.each do |care_id|
      care = Crm::MetaAdsCommentCare.find_by(id: care_id)
      if care.nil? || Crm::MetaAds::ComentariosIa::CuidarDaEspera.ligado?(care)
        redis { |conn| conn.srem(chave('CUIDADOS_PARADOS', inbox_id), care_id) }
        acordar!(inbox_id, care_id, '+inf')
      else
        acordar!(inbox_id, care_id, Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago.to_f)
      end
    end
  end

  def acordar!(inbox_id, care_id, ate)
    parados = chave('PARADOS', care_id)
    redis do |conn|
      conn.zrangebyscore(parados, '-inf', ate, with_scores: true).each_slice(LOTE) do |lote|
        conn.zadd(chave('FILA', inbox_id), lote.map { |id, momento| [momento, id] })
        conn.zrem(parados, lote.map(&:first))
      end
    end
  end

  # Para a tela do cuidado: quantas pessoas dele esperam a vez (`waiting`), os comentários que o dono pediu e ainda não acabaram
  # (`retrying`), em quantas horas a fila da caixa acaba, contando os outros posts (`hours`), e, terminado o último pedido do dono,
  # quais ele pediu (`asked`) e quantos a Meta aceitou (`retried`).
  def do_cuidado(care, inbox_ids)
    esperam, de_novo = redis { |conn| [conn.scard(chave('ESPERAM', care.id)), conn.smembers(chave('DE_NOVO', care.id))] }
    pedidos = de_novo.empty? ? redis { |conn| conn.smembers(chave('PEDIDO', care.id)) } : []
    horas = (na_fila(inbox_ids) / POR_HORA.to_f).ceil
    { waiting: esperam, retrying: de_novo, hours: esperam.zero? ? 0 : [horas, 1].max, asked: pedidos, retried: aceitos(care, pedidos) }
  end

  def na_fila(inbox_ids)
    chaves = inbox_ids.product(%w[FILA SAINDO DEPOIS]).map { |id, nome| chave(nome, id) }
    redis { |conn| chaves.sum { |nome| conn.zcard(nome) } }
  end

  def aceitos(care, comment_ids)
    return 0 if comment_ids.empty?

    REGISTRO.acoes(care.account_id).where(action: 'private_reply', comment_id: comment_ids).where.not(confirmed_at: nil).count
  end

  # Quem o dono mandou tentar de novo, para a tela dizer o resultado quando acabar. Sem pedido em andamento, o anterior sai.
  def guardar_pedido!(care, comment_ids)
    pedido = chave('PEDIDO', care.id)
    redis do |conn|
      conn.del(pedido) if conn.scard(chave('DE_NOVO', care.id)).zero?
      conn.sadd(pedido, comment_ids.map(&:to_s))
      conn.expire(pedido, Crm::MetaAds::ComentariosIa::Cuidar::JANELA.to_i)
    end
  end

  def pedido_andou!(care_id)
    redis { |conn| conn.expire(chave('PEDIDO', care_id), RESULTADO.to_i) }
  end

  # Lê só o começo da fila. Entra em SAINDO antes de deixar a FILA: o processo que morre no meio não perde ninguém.
  def escolher(inbox_id)
    agora = Time.current.to_f
    redis do |conn|
      next [] if conn.exists?(chave('FECHADA', inbox_id))

      devolver_vencidos(conn, inbox_id, agora)
      vagas = (conn.exists?(chave('ABERTA', inbox_id)) ? RAIAS : 1) - conn.zcard(chave('SAINDO', inbox_id))
      next [] unless vagas.positive?

      conn.zrange(chave('FILA', inbox_id), 0, vagas - 1).each do |id|
        conn.zadd(chave('SAINDO', inbox_id), PRAZO_DO_ENVIO.from_now.to_f, id)
        conn.zrem(chave('FILA', inbox_id), id)
      end
    end
  end

  # O prazo de SAINDO ou de DEPOIS passou: de volta à FILA, no lugar do comentário. Sem lugar, ele já saiu. O que passa do LOTE volta na
  # próxima chamada.
  def devolver_vencidos(conn, inbox_id, agora)
    %w[SAINDO DEPOIS].each do |nome|
      ids = conn.zrangebyscore(chave(nome, inbox_id), '-inf', agora, limit: [0, LOTE])
      next if ids.empty?

      voltam = ids.zip(conn.hmget(chave('LUGARES', inbox_id), *ids)).select(&:last)
      conn.zadd(chave('FILA', inbox_id), voltam.map { |id, dados| [ler(dados).comentario.momento.to_f, id] }) if voltam.any?
      conn.zrem(chave(nome, inbox_id), ids)
    end
  end

  def ler(dados)
    dados = JSON.parse(dados)
    Lugar.new(comentario: Crm::MetaAds::ComentariosIa::Comentario.new(**dados['comentario'].symbolize_keys), care_id: dados['care_id'],
              decisao: dados['decisao'], de_novo: dados['de_novo'])
  end

  def chave(nome, id)
    "#{PREFIXO}::#{nome}::#{id}"
  end

  def redis(&)
    Redis::Alfred.with(&)
  end
end
