# IA cuida dos comentários (#4010): a fila de quem espera o limite de mensagens por hora da Meta. São 750 respostas privadas por
# hora em cada conta do Instagram ou Página
# (https://developers.facebook.com/docs/messenger-platform/overview/rate-limiting). Num post que viraliza, a pessoa 751 não é
# recusada: ela espera, e recebe na ordem em que comentou, até os 7 dias que a Meta aceita.
#
# Quem espera está no banco: a linha `private_reply_waiting` (Registro::NA_FILA), com o lugar da pessoa. O Redis é só o atalho, uma
# fila por caixa, porque o limite é da conta. Se ele se perder, RefazerAFila monta tudo de novo a partir do banco, na mesma ordem. O
# lugar tem só ids e valores simples (Comentario#para_o_job), como nos argumentos dos jobs. A marca PRONTA some junto com o Redis: sem
# ela, ninguém é chamado e quem chega espera, até a fila estar inteira de novo.
#
# O lugar (LUGARES) dura do `entrar!` ao `sair!`. Enquanto isso, o comentário está em um destes:
# - FILA, uma por post da caixa, na ordem do comentário. `chamar` tira daqui, um post de cada vez (POSTS é o rodízio): quem comenta
#   num post pequeno não espera a fila inteira do que viralizou;
# - SAINDO: chamado, com prazo. Passado o prazo (o processo morreu, ou o job ainda não rodou), volta para a FILA;
# - DEPOIS: a Meta ou a IA não respondeu. Volta para a FILA passado ADIAMENTO, e os de trás passam.
# O rodízio pula o post pausado, ou com a chave da conta desligada (`posts_ligados`), e quem passou dos 7 dias: esses não falam com a
# Meta, e quem os tira é a varredura, uma leva por caixa de cada vez (`tirar_vencidos!`).
#
# O ritmo: RAIAS ao mesmo tempo e POR_MINUTO chamados por minuto. São 600 por hora, 80% do limite: o resto fica para o que sai fora da
# fila (o que a equipe manda pela tela e outros sistemas ligados à mesma conta). Limite de novo: `fechar!` para a caixa por PAUSA.
# Depois dela sai um só, para ver se a Meta voltou a aceitar (`abriu!`). A IA escreve antes do envio, e assim não escreve em vão.
module Crm::MetaAds::ComentariosIa::EsperaDoLimite # rubocop:disable Metrics/ModuleLength
  RAIAS = 5
  POR_MINUTO = 10
  PAUSA = 10.minutes
  ADIAMENTO = 10.minutes
  ABERTA = 2.minutes
  # Bem acima do que um envio leva.
  PRAZO_DO_ENVIO = 5.minutes
  # Quanto a tela ainda mostra o resultado do "Tentar de novo" depois que ele acaba.
  RESULTADO = 1.day
  TRAVA = 5.seconds
  # Quantos de cada vez: a trava é curta, e a leva de vencidos cabe em PRAZO_DO_ENVIO.
  LOTE = 200
  PREFIXO = 'COMENTARIOS_IA_ESPERA'.freeze
  CAIXAS = "#{PREFIXO}::CAIXAS".freeze
  PRONTA = "#{PREFIXO}::PRONTA".freeze
  # Onde está quem já deixou a FILA e ainda tem lugar.
  LISTAS = %w[SAINDO DEPOIS].freeze
  REGISTRO = Crm::MetaAds::ComentariosIa::Registro

  # O que a tela recebe quando não há cuidado.
  NINGUEM = { waiting: 0, retrying: [], hours: 0, retried: 0, asked: [], total_unknown: false, first_send: false }.freeze

  # Um lugar na fila. `de_novo`: foi o dono que pediu ("Tentar de novo", "Chamar no privado"). `pedido` (#4039): o material que a pessoa
  # pediu, como o Cuidar o leu; na vez, é o que abre a conversa de quem pediu numa resposta e não recebeu. `para_todos` (#4039): entrou por um
  # botão que manda a todos de uma vez, e o dono não decidiu por esta pessoa.
  Lugar = Struct.new(:comentario, :care_id, :decisao, :de_novo, :pedido, :para_todos, keyword_init: true) do
    def self.ler(texto)
      dados = JSON.parse(texto)
      new(comentario: Crm::MetaAds::ComentariosIa::Comentario.new(**dados['comentario'].symbolize_keys), care_id: dados['care_id'],
          decisao: dados['decisao'], de_novo: dados['de_novo'], pedido: dados['pedido'], para_todos: dados['para_todos'])
    end

    def texto
      { comentario: comentario.para_o_job, care_id: care_id, decisao: decisao, de_novo: de_novo, pedido: pedido, para_todos: para_todos }.to_json
    end

    def id
      comentario.comment_id.to_s
    end

    def momento
      comentario.momento.to_f
    end
  end

  module_function

  def entrar!(comentario, **)
    entrar_todos!([comentario], **)
  end

  # O banco vem antes de tudo, e gravado nele a pessoa já está esperando: um Redis fora do ar aqui não volta como erro para quem
  # chamou, que soltaria a leitura e decidiria de novo. RefazerAFila a põe no lugar. Entrar de novo não muda nada: a ordem é a do
  # comentário. `limite`: a Meta acabou de recusar o primeiro por limite, e a caixa dele para.
  # `primeira`: há nesta leva quem pode nunca ter recebido uma tentativa (#4039), e a tela não diz "de novo".
  # `lugar`: o que mais o lugar guarda (`de_novo`, `pedido`, `para_todos`).
  def entrar_todos!(comentarios, care:, decisao:, limite: false, primeira: false, **lugar) # rubocop:disable Metrics/ParameterLists
    lugares = comentarios.map do |comentario|
      Lugar.new(comentario: comentario, care_id: care.id, decisao: decisao, **lugar)
    end
    no_banco!(care, lugares)
    begin
      fechar!(comentarios.first.inbox_id) if limite
      guardar_pedido!(care, lugares.map(&:id), primeira: primeira) if lugar[:de_novo]
      na_vez_deles!(lugares)
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: care.account).capture_exception
    end
  end

  def na_vez_deles!(lugares)
    por!(lugares)
    lugares.map { |lugar| lugar.comentario.inbox_id }.uniq.each { |inbox_id| chamar(inbox_id) }
    Crm::MetaAds::ComentariosIa::RefazerAFilaJob.perform_later if !pronta? && Crm::MetaAds::ComentariosIa::RefazerAFila.precisa?
  end

  # A fila no Redis está inteira? Não, se ele se perdeu e RefazerAFila ainda não acabou.
  def pronta?
    redis { |conn| conn.exists?(PRONTA) }
  end

  def no_banco!(care, lugares)
    esperas = lugares.map { |lugar| [Crm::MetaAds::ComentariosIa::Cuidar.registrado(lugar.comentario, care), lugar.texto] }
    REGISTRO.gravar_esperas!(care.account_id, esperas)
  end

  # Devolve só quem entrou agora: quem já tem lugar fica onde está. Tudo ou nada: quem tem lugar está sempre em alguma das listas. Se
  # não está, o Redis perdeu uma parte, e a pessoa entra de novo.
  def por!(lugares)
    lugares.group_by { |lugar| lugar.comentario.inbox_id }.flat_map do |inbox_id, da_caixa|
      da_caixa.each_slice(LOTE).flat_map { |lote| redis { |conn| por_na_caixa!(conn, inbox_id, lote) } }
    end
  end

  # A caixa e os posts com fila também voltam, se foi só isso que se perdeu. O post só com gente em DEPOIS não entra no rodízio.
  def por_na_caixa!(conn, inbox_id, lote)
    onde = onde_estao(conn, inbox_id, lote)
    faltam = onde.filter_map { |lugar, texto, listas| lugar if texto.nil? || listas.none? }
    conn.multi do |tudo|
      tudo.sadd(CAIXAS, [inbox_id.to_s])
      posts_com_fila(onde).each { |care_id| tudo.zadd(chave('POSTS', inbox_id), 0, care_id, nx: true) }
      faltam.each { |lugar| dar_lugar!(tudo, inbox_id, lugar) }
    end
    faltam
  end

  # [lugar, o que está em LUGARES, [está na FILA?, e em cada uma das LISTAS?]], lido de uma vez só, para ninguém mudar de lista no meio.
  def onde_estao(conn, inbox_id, lote)
    fora_da_fila = LISTAS.map { |nome| chave(nome, inbox_id) }
    textos, *listas = conn.multi do |tudo|
      tudo.hmget(chave('LUGARES', inbox_id), *lote.map(&:id))
      lote.each { |lugar| [fila(inbox_id, lugar.care_id), *fora_da_fila].each { |lista| tudo.zscore(lista, lugar.id) } }
    end
    lote.zip(textos, listas.each_slice(LISTAS.size + 1))
  end

  def posts_com_fila(onde)
    onde.filter_map { |lugar, _, listas| lugar.care_id.to_s if listas.first }.uniq
  end

  def dar_lugar!(conn, inbox_id, lugar)
    conn.hset(chave('LUGARES', inbox_id), lugar.id, lugar.texto)
    conn.sadd(chave(lugar.de_novo ? 'DE_NOVO' : 'ESPERAM', lugar.care_id), [lugar.id])
    na_fila!(conn, inbox_id, lugar)
  end

  # O post entra no rodízio na frente: ele ainda não teve a vez.
  def na_fila!(conn, inbox_id, lugar)
    conn.zadd(fila(inbox_id, lugar.care_id), lugar.momento, lugar.id)
    conn.zadd(chave('POSTS', inbox_id), 0, lugar.care_id.to_s, nx: true)
  end

  # Tudo ou nada, como na entrada: sem o lugar, ninguém mais tiraria a pessoa da conta da tela.
  def sair!(inbox_id, comment_id)
    id = comment_id.to_s
    lugar = lugar(inbox_id, id)
    redis do |conn|
      conn.multi do |tudo|
        tudo.hdel(chave('LUGARES', inbox_id), id)
        LISTAS.each { |nome| tudo.zrem(chave(nome, inbox_id), id) }
        next unless lugar

        tudo.zrem(fila(inbox_id, lugar.care_id), id)
        %w[DE_NOVO ESPERAM].each { |nome| tudo.srem(chave(nome, lugar.care_id), id) }
      end
    end
  end

  def lugar(inbox_id, comment_id)
    texto = redis { |conn| conn.hget(chave('LUGARES', inbox_id), comment_id.to_s) }
    texto && Lugar.ler(texto)
  end

  # Quem chega agora espera nesta caixa? Sim com gente na frente, e na pausa do limite mesmo sem ninguém: a Meta recusaria. Quem está
  # adiado ou num post pausado não segura ninguém. Com o Redis perdido, quem sabe é o banco.
  def gente_na_vez?(inbox_id)
    no_redis = redis do |conn|
      conn.exists?(chave('FECHADA', inbox_id)) || conn.zcard(chave('SAINDO', inbox_id)).positive? || posts_ligados(conn, inbox_id).any?
    end
    no_redis || (!pronta? && espera_no_banco?(inbox_id))
  end

  def espera_no_banco?(inbox_id)
    REGISTRO.lugares_da_espera(Inbox.where(id: inbox_id).pick(:account_id), lote: LOTE) do |textos|
      return true if textos.any? { |texto| Lugar.ler(texto).comentario.inbox_id.to_i == inbox_id.to_i }
    end
    false
  end

  def fechar!(inbox_id)
    redis do |conn|
      conn.set(chave('FECHADA', inbox_id), 1, ex: PAUSA.to_i)
      conn.del(chave('ABERTA', inbox_id))
    end
  end

  def fechada?(inbox_id)
    redis { |conn| conn.exists?(chave('FECHADA', inbox_id)) }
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

  # O limite de novo, ou o post pausado depois que ele foi chamado: volta para o lugar dele.
  def devolver!(lugar)
    redis { |conn| na_fila!(conn, lugar.comentario.inbox_id, lugar) }
  end

  def adiar!(inbox_id, comment_id)
    redis { |conn| conn.zadd(chave('DEPOIS', inbox_id), ADIAMENTO.from_now.to_f, comment_id.to_s) }
  end

  # Dois que acabam juntos disputam a trava, que dura milissegundos: quem perde tenta de novo, para nenhuma raia ficar parada.
  def chamar(inbox_id)
    escolhidos = []
    3.times do
      break if Redis::LockManager.new.with_lock(chave('TRAVA', inbox_id), TRAVA) { escolhidos = escolher(inbox_id) }

      sleep(0.1)
    end
    escolhidos.each { |comment_id| Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob.perform_later(inbox_id, comment_id) }
    no_proximo_minuto(inbox_id)
  end

  # O minuto encheu com gente ainda na vez: a caixa recomeça quando ele virar. Uma marca por minuto, para não juntar jobs.
  def no_proximo_minuto(inbox_id)
    marcou = redis do |conn|
      next if parada?(conn, inbox_id) || conn.zcard(chave('POSTS', inbox_id)).zero? || cabem_no_minuto(conn, inbox_id).positive?

      conn.set(chave('MARCADA', "#{inbox_id}::#{minuto}"), 1, nx: true, ex: 2.minutes.to_i)
    end
    return unless marcou

    Crm::MetaAds::ComentariosIa::EsperaDoLimiteVarreduraJob.set(wait_until: Time.current.beginning_of_minute + 1.minute).perform_later(inbox_id)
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

  # Quem passou dos 7 dias, com o cuidado ligado ou não, sai da FILA para o dono ver o porquê: até LOTE. Fica em DEPOIS enquanto a
  # varredura cuida dele: se ela morrer no meio, ele volta.
  def tirar_vencidos!(inbox_id)
    redis do |conn|
      conn.zrange(chave('POSTS', inbox_id), 0, -1).each_with_object([]) do |care_id, vencidos|
        ids = conn.zrangebyscore(fila(inbox_id, care_id), '-inf', "(#{janela}", limit: [0, LOTE - vencidos.size])
        ids.each { |id| tirar_da_fila(conn, inbox_id, care_id, id, para: 'DEPOIS') }
        proximo_post(conn, inbox_id, care_id) if ids.any?
        vencidos.concat(ids)
      end
    end
  end

  # Os posts do rodízio que podem mandar agora, o que esperou mais primeiro. O do cuidado apagado também: a pessoa precisa ficar livre.
  def posts_ligados(conn, inbox_id)
    ids = conn.zrange(chave('POSTS', inbox_id), 0, -1)
    return ids if ids.empty?

    cuidados = Crm::MetaAdsCommentCare.where(id: ids).includes(:account)
    ids - cuidados.reject { |care| Crm::MetaAds::ComentariosIa::CuidarDaEspera.ligado?(care) }.map { |care| care.id.to_s }
  end

  # Para a tela do cuidado: quantas pessoas dele esperam a vez (`waiting`), os comentários que o dono pediu e ainda não acabaram
  # (`retrying`), em quantas horas a gente dele acaba (`hours`) e, terminado o último pedido do dono, quais ele pediu (`asked`) e quantos
  # a Meta aceitou (`retried`). `total_unknown`: o Redis perdeu a lista do pedido, e a tela não dá um total.
  def do_cuidado(care, inbox_ids)
    esperam, de_novo, pedidos = redis do |conn|
      [conn.scard(chave('ESPERAM', care.id)), *%w[DE_NOVO PEDIDO].map { |nome| conn.smembers(chave(nome, care.id)) }]
    end
    pedidos_prontos = de_novo.empty? ? pedidos : []
    { waiting: esperam, retrying: de_novo, hours: esperam.zero? ? 0 : horas(esperam + de_novo.size, inbox_ids), asked: pedidos_prontos,
      retried: aceitos(care, pedidos_prontos), total_unknown: de_novo.any? && pedidos.empty?, first_send: pedidos.any? && primeira?(care.id) }
  end

  # No rodízio, a gente deste post divide a caixa com a dos outros: espera no máximo uma volta de todos por pessoa, ou a caixa inteira.
  def horas(quantos, inbox_ids)
    por_post = redis do |conn|
      posts = inbox_ids.flat_map { |inbox_id| posts_ligados(conn, inbox_id).map { |care_id| fila(inbox_id, care_id) } }
      conn.pipelined { |juntas| posts.each { |post| juntas.zcard(post) } }
    end
    na_frente = (quantos * por_post.size).clamp(quantos, [por_post.sum, quantos].max)
    (na_frente / (POR_MINUTO * 60.0)).ceil
  end

  def aceitos(care, comment_ids)
    return 0 if comment_ids.empty?

    REGISTRO.acoes(care.account_id).where(action: 'private_reply', comment_id: comment_ids).where.not(confirmed_at: nil).count
  end

  # Quem o dono mandou tentar de novo, para a tela dizer o resultado quando acabar. Sem pedido em andamento, o anterior sai. Com um em
  # andamento e a lista dele perdida, não começa outra: o total sairia errado.
  def guardar_pedido!(care, comment_ids, primeira: false)
    pedido = chave('PEDIDO', care.id)
    redis do |conn|
      em_andamento = conn.scard(chave('DE_NOVO', care.id)).positive?
      next if em_andamento && !conn.exists?(pedido)

      conn.del(pedido) unless em_andamento
      conn.sadd(pedido, comment_ids.map(&:to_s))
      conn.expire(pedido, Crm::MetaAds::ComentariosIa::Cuidar::JANELA.to_i)
      marcar_primeira(conn, care.id, primeira) if primeira || !em_andamento
    end
  end

  # Num pedido que se junta a outro em andamento, basta um dos dois ser a primeira vez: "Mandando para N pessoas" serve para todos, e
  # "de novo" não. Perdida com o Redis, a tela só troca "Mandando" por "Mandando de novo".
  def marcar_primeira(conn, care_id, primeira)
    marca = chave('PRIMEIRA', care_id)
    primeira ? conn.set(marca, 1, ex: Crm::MetaAds::ComentariosIa::Cuidar::JANELA.to_i) : conn.del(marca)
  end

  def primeira?(care_id)
    redis { |conn| conn.exists?(chave('PRIMEIRA', care_id)) }
  end

  def esquecer_pedido!(care_id)
    redis { |conn| conn.del(chave('PEDIDO', care_id)) }
  end

  # Alguém do pedido acabou. O prazo do resultado só começa quando não falta mais ninguém: a fila pode levar dias, pausada.
  def pedido_andou!(care_id)
    redis { |conn| conn.expire(chave('PEDIDO', care_id), RESULTADO.to_i) if conn.scard(chave('DE_NOVO', care_id)).zero? }
  end

  # Um de cada post por vez, o que esperou mais desde a última vez dele primeiro. Lê só o começo de cada fila.
  def escolher(inbox_id)
    redis do |conn|
      next [] if parada?(conn, inbox_id)

      voltar_para_a_fila(conn, inbox_id)
      raias = (conn.exists?(chave('ABERTA', inbox_id)) ? RAIAS : 1) - conn.zcard(chave('SAINDO', inbox_id))
      escolhidos = do_rodizio(conn, inbox_id, [raias, cabem_no_minuto(conn, inbox_id)].min)
      contar_no_minuto(conn, inbox_id, escolhidos.size) if escolhidos.any?
      escolhidos
    end
  end

  # Em pausa pelo limite, ou com a fila ainda por refazer: ninguém sai.
  def parada?(conn, inbox_id)
    conn.exists?(chave('FECHADA', inbox_id)) || !conn.exists?(PRONTA)
  end

  # Quem passou dos 7 dias fica para `tirar_vencidos!`: não ocupa raia nem minuto, e os de trás não esperam por ele.
  def do_rodizio(conn, inbox_id, vagas)
    return [] unless vagas.positive?

    posts = posts_ligados(conn, inbox_id)
    escolhidos = []
    while escolhidos.size < vagas && (care_id = posts.shift)
      id = conn.zrangebyscore(fila(inbox_id, care_id), janela, '+inf', limit: [0, 1]).first
      if id
        tirar_da_fila(conn, inbox_id, care_id, id)
        escolhidos << id
        posts << care_id
      end
      proximo_post(conn, inbox_id, care_id)
    end
    escolhidos
  end

  def janela
    Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago.to_f
  end

  # Entra na outra lista antes de deixar a FILA: o processo que morre no meio não perde ninguém.
  def tirar_da_fila(conn, inbox_id, care_id, id, para: 'SAINDO')
    conn.zadd(chave(para, inbox_id), PRAZO_DO_ENVIO.from_now.to_f, id)
    conn.zrem(fila(inbox_id, care_id), id)
  end

  # O post vai para o fim do rodízio. Sem mais ninguém, sai dele, e volta se alguém entrou nesse instante.
  def proximo_post(conn, inbox_id, care_id)
    posts = chave('POSTS', inbox_id)
    return conn.zadd(posts, conn.incr(chave('VOLTA', inbox_id)), care_id) if conn.zcard(fila(inbox_id, care_id)).positive?

    conn.zrem(posts, care_id)
    conn.zadd(posts, 0, care_id, nx: true) if conn.zcard(fila(inbox_id, care_id)).positive?
  end

  # O prazo de SAINDO ou de DEPOIS passou: de volta à FILA, no lugar do comentário. Sem lugar, ele já saiu. O que passa do LOTE volta
  # na próxima chamada.
  def voltar_para_a_fila(conn, inbox_id)
    LISTAS.each do |nome|
      ids = conn.zrangebyscore(chave(nome, inbox_id), '-inf', Time.current.to_f, limit: [0, LOTE])
      next if ids.empty?

      conn.hmget(chave('LUGARES', inbox_id), *ids).compact.each { |texto| na_fila!(conn, inbox_id, Lugar.ler(texto)) }
      conn.zrem(chave(nome, inbox_id), ids)
    end
  end

  def cabem_no_minuto(conn, inbox_id)
    POR_MINUTO - conn.get(chave('MINUTO', "#{inbox_id}::#{minuto}")).to_i
  end

  def contar_no_minuto(conn, inbox_id, quantos)
    conta = chave('MINUTO', "#{inbox_id}::#{minuto}")
    conn.incrby(conta, quantos)
    conn.expire(conta, 2.minutes.to_i)
  end

  def minuto
    Time.current.to_i / 60
  end

  def fila(inbox_id, care_id)
    chave('FILA', "#{inbox_id}::#{care_id}")
  end

  def chave(nome, id)
    "#{PREFIXO}::#{nome}::#{id}"
  end

  def redis(&)
    Redis::Alfred.with(&)
  end
end
