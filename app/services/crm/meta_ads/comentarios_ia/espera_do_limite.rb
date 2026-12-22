# IA cuida dos comentários (#4010): a fila de quem espera o limite de mensagens por hora da Meta. São 750 respostas privadas por
# hora em cada conta do Instagram ou Página
# (https://developers.facebook.com/docs/messenger-platform/overview/rate-limiting). Num post que viraliza, a pessoa 751 não é
# recusada: ela espera, e recebe na ordem em que comentou, até os 7 dias que a Meta aceita.
#
# - Uma fila por caixa, porque o limite é da conta. No Redis, só ids e valores simples (Comentario#para_o_job), como nos
#   argumentos dos jobs. O que a pessoa tem a ver com ela fica no banco: a linha `private_reply_waiting` (Registro::NA_FILA).
#   Se o Redis se perder, ninguém recebe duas vezes, e o Painel mostra quem ficou de fora quando os 7 dias passam.
# - `entrar!`: o motor bateu no limite, ou já há gente na frente. `chamar`: põe em jobs os primeiros da fila, até RAIAS ao mesmo
#   tempo. Cada um que termina chama o próximo; a varredura (EsperaDoLimiteVarreduraJob) recomeça depois de uma pausa.
# - Limite de novo: `fechar!` para a fila da caixa por PAUSA. Depois dela sai um só, para ver se a Meta voltou a aceitar
#   (`abriu!`); só então voltam todas as raias. A IA escreve antes do envio, e assim não escreve em vão para várias pessoas.
# - `adiar!`: aquele comentário não pôde sair agora (cuidado pausado, Meta ou IA fora do ar) e deixa os de trás passarem.
module Crm::MetaAds::ComentariosIa::EsperaDoLimite
  POR_HORA = 750
  RAIAS = 5
  PAUSA = 10.minutes
  ADIAMENTO = 10.minutes
  ABERTA = 2.minutes
  # Bem acima do que um envio leva: passado isso, o processo morreu, e o comentário volta a ser chamado.
  PRAZO_DO_ENVIO = 5.minutes
  # Quanto a tela ainda mostra o resultado do "Tentar de novo" depois que ele acaba.
  RESULTADO = 1.day
  TRAVA = 5.seconds
  PREFIXO = 'COMENTARIOS_IA_ESPERA'.freeze
  CAIXAS = "#{PREFIXO}::CAIXAS".freeze
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro

  # O que a tela recebe quando não há fila nem "Tentar de novo".
  NINGUEM = { waiting: 0, retrying: [], hours: 0, retried: 0 }.freeze

  # Um lugar na fila. `de_novo`: foi o dono que pediu ("Tentar de novo").
  Lugar = Struct.new(:comentario, :care_id, :decisao, :de_novo, keyword_init: true)

  module_function

  # Entrar de novo no mesmo lugar não muda nada: a ordem é a do comentário.
  def entrar!(comentario, care:, decisao:, de_novo: false)
    inbox_id = comentario.inbox_id
    lugar = { comentario: comentario.para_o_job, care_id: care.id, decisao: decisao, de_novo: de_novo }
    redis do |conn|
      conn.hsetnx(chave('LUGARES', inbox_id), comentario.comment_id.to_s, lugar.to_json)
      conn.zadd(chave('FILA', inbox_id), comentario.momento.to_f, comentario.comment_id.to_s)
      conn.sadd(CAIXAS, inbox_id.to_s)
    end
    registrado = Crm::MetaAds::ComentariosIa::Cuidar.registrado(comentario, care)
    REGISTRO.linha(registrado, REGISTRO::NA_FILA).exists? || REGISTRO.gravar!(registrado, REGISTRO::NA_FILA)
    chamar(inbox_id)
  end

  def sair!(inbox_id, comment_id)
    redis do |conn|
      conn.zrem(chave('FILA', inbox_id), comment_id.to_s)
      conn.hdel(chave('LUGARES', inbox_id), comment_id.to_s)
      conn.zrem(chave('DEPOIS', inbox_id), comment_id.to_s)
    end
  end

  def tem_gente?(inbox_id)
    redis { |conn| conn.zcard(chave('FILA', inbox_id)) }.positive?
  end

  def lugar(inbox_id, comment_id)
    dados = redis { |conn| conn.hget(chave('LUGARES', inbox_id), comment_id.to_s) }
    dados && ler(dados)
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

  def adiar!(inbox_id, comment_id)
    redis { |conn| conn.zadd(chave('DEPOIS', inbox_id), ADIAMENTO.from_now.to_f, comment_id.to_s) }
  end

  # O envio deste comentário acabou, de qualquer jeito: a raia fica livre para o próximo.
  def terminou!(inbox_id, comment_id)
    redis { |conn| conn.zrem(chave('SAINDO', inbox_id), comment_id.to_s) }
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

  # As caixas com gente na fila. A que esvaziou sai da lista, e volta se alguém entrou nesse instante.
  def caixas
    ids = redis { |conn| conn.smembers(CAIXAS) }
    ids.reject { |id| tem_gente?(id) }.each do |id|
      redis { |conn| conn.srem(CAIXAS, id) }
      redis { |conn| conn.sadd(CAIXAS, id) } if tem_gente?(id)
    end
    ids.select { |id| tem_gente?(id) }.map(&:to_i)
  end

  # Para a tela do cuidado: quantas pessoas deste cuidado esperam a vez (`waiting`), os comentários do "Tentar de novo" que ainda
  # não acabou (`retrying`), em quantas horas a fila da caixa acaba, contando os outros posts dela (`hours`), e quantas pessoas o
  # último "Tentar de novo" alcançou (`retried`).
  def do_cuidado(care, inbox_ids)
    lugares = inbox_ids.flat_map { |id| redis { |conn| conn.hvals(chave('LUGARES', id)) }.map { |dados| ler(dados) } }
    de_novo, na_vez = lugares.select { |lugar| lugar.care_id == care.id }.partition(&:de_novo)
    { waiting: na_vez.size, retrying: de_novo.map { |lugar| lugar.comentario.comment_id.to_s }, hours: (lugares.size / POR_HORA.to_f).ceil,
      retried: de_novo.empty? ? alcancadas(care) : 0 }
  end

  # Quem o dono mandou tentar de novo, para a tela dizer quantas receberam quando acabar. `novo`: não há pedido em andamento, e o
  # resultado do anterior sai.
  def guardar_pedido!(care, comment_ids, novo: false)
    pedido = chave('PEDIDO', care.id)
    redis do |conn|
      conn.del(pedido) if novo
      conn.sadd(pedido, comment_ids.map(&:to_s))
      conn.expire(pedido, Crm::MetaAds::ComentariosIa::Cuidar::JANELA.to_i)
    end
  end

  def pedido_andou!(care_id)
    redis { |conn| conn.expire(chave('PEDIDO', care_id), RESULTADO.to_i) }
  end

  def alcancadas(care)
    pedido = redis { |conn| conn.smembers(chave('PEDIDO', care.id)) }
    return 0 if pedido.empty?

    REGISTRO.acoes(care.account_id).where(action: 'private_reply', comment_id: pedido).where.not(confirmed_at: nil).count
  end

  def escolher(inbox_id)
    agora = Time.current.to_f
    redis do |conn|
      next [] if conn.exists?(chave('FECHADA', inbox_id))

      saindo = conn.zrangebyscore(chave('SAINDO', inbox_id), agora, '+inf')
      vagas = (conn.exists?(chave('ABERTA', inbox_id)) ? RAIAS : 1) - saindo.size
      next [] unless vagas.positive?

      fora = saindo + conn.zrangebyscore(chave('DEPOIS', inbox_id), agora, '+inf')
      escolhidos = (conn.zrange(chave('FILA', inbox_id), 0, -1) - fora).first(vagas)
      escolhidos.each { |id| conn.zadd(chave('SAINDO', inbox_id), PRAZO_DO_ENVIO.from_now.to_f, id) }
      escolhidos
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
