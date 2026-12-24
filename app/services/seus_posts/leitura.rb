# Seus posts (#2302, F1 #2304): o que a página mostra de um perfil.
#
# Perfis são as caixas da conta com Instagram (login do Instagram) ou Página do Facebook que a pessoa vê
# (InboxPolicy#show?, SeusPosts::Caixa); a Página com Instagram ligado continua sendo Página (#2321). Caixa que a pessoa não vê
# nem aparece: nome, posts e números do perfil saem do mesmo lugar que a caixa (revisão final do #2312). O id do
# perfil é do canal ("instagram-12", "facebook-3"). Sem perfil escolhido, o primeiro.
#
# Do perfil escolhido: os números do período com o anterior (Crm::MetaAds::Organico, os mesmos da aba de Anúncios,
# sem os melhores posts), as conversas da caixa no período e no anterior, e os posts (SeusPosts::Posts). Os posts são
# lidos uma vez para os 90 dias e filtrados aqui pelo período. Cada leitura da Meta fica 15 minutos guardada; a última
# boa fica um dia, para servir quando a Meta falhar ou passar do tempo (`stale: true`), tudo em SeusPosts::Guardado. Meta
# fora nos números: o perfil vem `unavailable`; só nos posts: os números ficam e os posts vêm `posts_status: 'unavailable'`.
#
# Quem acabou de publicar não espera os 15 minutos (#3317): com `atualizar`, a lista de posts é lida de novo na Meta, no
# máximo uma vez a cada RELEITURA por perfil, seja quem for que pediu. Antes disso vem a lista guardada. `posts_recent`
# diz se a lista acabou de ser lida (a tela não precisa pedir de novo). Meta fora: a lista guardada, com `posts_stale`.
#
# F2 (#2305), com a flag `seus_posts_comentarios`: cada post vem com `waiting`, os comentários que esperam a conta
# (SeusPosts::Esperando), sem os que já receberam o privado nem os que Cuidar dos comentários tira da fila (#4059, ForaDaEspera): o
# número é o mesmo que a pessoa encontra ao abrir. Como o perfil só aparece para quem vê a caixa, quem não vê
# nunca recebe a contagem. Sem a permissão de ler comentários ou com a Meta fora nessa leitura, `waiting` nulo (nunca 0)
# e `waiting_status` diz o motivo; os números e os posts continuam. Em `needs_permission`, `waiting_reason` separa o login
# vencido ('login', entrar resolve) da permissão que a Meta não concedeu ('permission', quem libera somos nós, #4093). A
# recusa só dos posts traz o mesmo em `posts_reason`.
class SeusPosts::Leitura
  include SeusPosts::Guardado

  DIAS = Crm::MetaAds::Organico::Periodo::DIAS
  CACHE_VERSION = 'v2'.freeze
  NOME_TTL = 30.days
  FLAG_COMENTARIOS = 'seus_posts_comentarios'.freeze

  class PerfilDesconhecido < StandardError; end

  def initialize(account:, perfil:, days:, viewer:, atualizar: false)
    @account = account
    @perfil_id = perfil
    @periodo = Crm::MetaAds::Organico::Periodo.new(days, zona: zona)
    @viewer = viewer
    @atualizar = atualizar
  end

  # A chave de uma leitura guardada desta conta.
  def self.chave(account_id, sufixo)
    "seus_posts:#{CACHE_VERSION}:#{account_id}:#{sufixo}"
  end

  # Depois de uma ação num comentário, ou de um login novo na caixa (#4093: a recusa também fica guardada), "esperando
  # você" do perfil é lido de novo na próxima vez. A última leitura boa também sai: com a Meta fora, ela traria de volta
  # o comentário que acabou de ser cuidado.
  def self.esquecer_esperando(account, canal)
    chave = chave(account.id, "esperando:#{SeusPosts::Perfil.id_do(canal)}")
    Rails.cache.delete_multi([chave, "#{chave}:ultima"])
  end

  def perform
    canal = escolhido
    {
      days: @periodo.dias, from: @periodo.de, to: @periodo.ate,
      perfil: canal && perfil(canal),
      perfis: canais.map { |item| { id: id_do(item), network: rede(item), name: Rails.cache.read(chave_do_nome(item)) } }
    }
  end

  # O post `post_id` do perfil escolhido, da mesma lista guardada dos posts: { status:, post:, normal: }. Post que não
  # está na lista (de outro perfil, ou de antes de SeusPosts::Posts::HISTORICO_DIAS) vem nil. Sem a lista, só o status.
  # Com `contar`, quem espera vem da mesma contagem do cartão da lista (`waiting`, `waiting_more`), não da página de
  # comentários. Só a tela do post conta: as ações só conferem que o post é do perfil.
  def post(post_id, contar: false)
    canal = escolhido
    prazo = SeusPosts::Orcamento.prazo
    lidos = posts_lidos(canal, prazo)
    return lidos.slice(:status, :reason) unless lidos[:status] == 'ok'

    achado = lidos[:posts].find { |item| item[:id].to_s == post_id.to_s }
    return unless achado

    { status: 'ok', post: contar ? esperando(canal, [achado], prazo)[:posts].first : achado, normal: lidos[:normal] }
  rescue Crm::MetaAds::Organico::Indisponivel
    { status: 'unavailable' }
  end

  private

  # Números e posts dividem o teto de tempo do perfil (SeusPosts::Orcamento).
  def perfil(canal)
    prazo = SeusPosts::Orcamento.prazo
    numeros = ler_numeros(canal, prazo)
    base = { id: id_do(canal), network: rede(canal), inbox_id: canal.inbox.id, **numeros.except(:top_posts) }
    return base unless numeros[:status] == 'ok'

    guardar_nome(canal, numeros)
    base.merge(messages: mensagens(canal.inbox, numeros), **ler_posts(canal, prazo))
  rescue Crm::MetaAds::Organico::Indisponivel => e
    Rails.logger.warn("[SeusPosts] conta=#{@account.id} perfil=#{id_do(canal)} status=unavailable code=#{e.codigo}")
    { id: id_do(canal), network: rede(canal), inbox_id: canal.inbox.id, status: 'unavailable' }
  end

  # As conversas do período e, quando os números se comparam com o anterior, as do anterior.
  def mensagens(inbox, numeros)
    caixa = SeusPosts::Caixa.new(inbox: inbox, viewer: @viewer)
    anterior = caixa.conversas(@periodo.intervalo_anterior) if numeros[:previous]
    { count: caixa.conversas(@periodo.intervalo), previous: anterior }
  end

  # Os posts do período, o normal e se a lista parou no teto de posts lidos.
  def ler_posts(canal, prazo)
    lidos = posts_lidos(canal, prazo)
    return { posts_status: lidos[:status], posts_reason: lidos[:reason], posts: [], normal: nil } unless lidos[:status] == 'ok'

    inicio = @periodo.atual[:since]
    posts = lidos[:posts].select { |post| Time.zone.parse(post[:created_time].to_s).to_i >= inicio }
    { posts_status: 'ok', normal: lidos[:normal], posts_truncated: lidos[:truncated] == true, posts_stale: lidos[:stale] == true,
      posts_recent: recente?(lidos), **esperando(canal, posts, prazo) }
  rescue Crm::MetaAds::Organico::Indisponivel => e
    Rails.logger.warn("[SeusPosts] conta=#{@account.id} perfil=#{id_do(canal)} posts=unavailable code=#{e.codigo}")
    { posts_status: 'unavailable', posts: [], normal: nil }
  end

  def posts_lidos(canal, prazo)
    guardado("posts:#{id_do(canal)}", atualizar: @atualizar) do
      SeusPosts::Posts.para(canal, periodo: @periodo, prazo: prazo).perform.merge(lidos_em: Time.current.to_i)
    end
  end

  # "Esperando você" (F2): sem a flag, os posts vêm como no F1.
  def esperando(canal, posts, prazo)
    return { posts: posts } unless @account.feature_enabled?(FLAG_COMENTARIOS)

    lidos = guardado("esperando:#{id_do(canal)}", tambem: %w[needs_permission]) do
      SeusPosts::Esperando.new(channel: canal, periodo: @periodo, prazo: prazo).perform
    end
    return sem_esperando(posts, lidos[:status]).merge(waiting_reason: lidos[:reason]) unless lidos[:status] == 'ok'

    pendentes, fora = quem_espera(canal, lidos, posts)
    { posts: posts.map { |post| post.merge(contagem(pendentes[post[:id].to_s], fora)) }, waiting_status: 'ok' }
  rescue Crm::MetaAds::Organico::Indisponivel => e
    Rails.logger.warn("[SeusPosts] conta=#{@account.id} perfil=#{id_do(canal)} esperando=unavailable code=#{e.codigo}")
    sem_esperando(posts, 'unavailable')
  end

  # [pendentes, ids que não esperam], só dos posts que vão para a tela.
  def quem_espera(canal, lidos, posts)
    pendentes = lidos[:pendentes].slice(*posts.map { |post| post[:id].to_s })
    privado = com_privado(canal, pendentes)
    espera = SeusPosts::ForaDaEspera.new(@account, canal, lidos[:linhas].to_h)
    [espera.sem_o_resto_antigo(pendentes), privado + espera.ids(pendentes, privado)]
  end

  def sem_esperando(posts, status)
    { posts: posts.map { |post| post.merge(waiting: nil) }, waiting_status: status }
  end

  # Post que não veio na leitura dos comentários (publicado depois dela): sem número, nunca 0. Os comentários do
  # anúncio do post (#2804) entram só para quem pode abrir Anúncios, que é onde eles estão; `waiting_ads` diz quantos
  # esperam em cada anúncio.
  def contagem(pendente, fora)
    return { waiting: nil } if pendente.nil?

    ve = ve_anuncios?(pendente)
    por_anuncio = ve ? pendente[:anuncios].to_h.transform_values { |anuncio| (anuncio[:ids] - fora).size } : {}
    base = { waiting: (pendente[:ids] - fora).size + por_anuncio.values.sum, waiting_more: pendente[:mais] || (ve && anuncios_mais?(pendente)) }
    por_anuncio.empty? ? base : base.merge(waiting_ads: por_anuncio)
  end

  def anuncios_mais?(pendente)
    pendente[:anuncios_mais] == true || pendente[:anuncios].to_h.values.any? { |anuncio| anuncio[:mais] }
  end

  def ve_anuncios?(pendente)
    return false if pendente[:anuncios].blank? && !pendente[:anuncios_mais]

    @anuncios_visiveis = SeusPosts::Anuncios.visiveis?(@account, @viewer) unless defined?(@anuncios_visiveis)
    @anuncios_visiveis
  end

  # Quem já recebeu o privado não espera mais. Lido do banco a cada vez: o privado de agora já conta.
  def com_privado(canal, pendentes)
    ids = pendentes.values.flat_map { |pendente| pendente[:ids] + pendente[:anuncios].to_h.values.flat_map { |anuncio| anuncio[:ids] } }
    return [] if ids.empty?

    Crm::MetaAdsCommentAction.where(account_id: @account.id, network: rede(canal), action: 'private_reply', comment_id: ids)
                             .reject(&:abandoned?).map(&:comment_id)
  end

  # O nome do perfil na Meta (@usuario do Instagram, nome da Página), para a escolha do perfil no topo sem uma chamada
  # por perfil: fica guardado quando o perfil é lido. Perfil ainda não lido vai sem nome, e a tela diz a rede.
  def guardar_nome(canal, numeros)
    nome = numeros[:username] ? "@#{numeros[:username]}" : numeros[:name]
    Rails.cache.write(chave_do_nome(canal), nome, expires_in: NOME_TTL) if nome.present?
  end

  def chave_do_nome(canal)
    self.class.chave(@account.id, "nome:#{id_do(canal)}")
  end

  def ler_numeros(canal, prazo)
    guardado("numeros:#{id_do(canal)}:#{@periodo.dias}") do
      classe_dos_numeros(canal).new(channel: canal, periodo: @periodo, prazo: prazo).perform
    end
  end

  def classe_dos_numeros(canal)
    canal.is_a?(Channel::Instagram) ? SeusPosts::NumerosInstagram : SeusPosts::NumerosPagina
  end

  def escolhido
    return canais.first unless @perfil_id

    canais.find { |canal| id_do(canal) == @perfil_id } || raise(PerfilDesconhecido)
  end

  def canais
    @canais ||= SeusPosts::Perfil.canais(@account).select { |canal| SeusPosts::Caixa.new(inbox: canal.inbox, viewer: @viewer).ve? }
  end

  def id_do(canal)
    SeusPosts::Perfil.id_do(canal)
  end

  def rede(canal)
    SeusPosts::Perfil.rede(canal)
  end

  def zona
    (@account.reporting_timezone.present? && ActiveSupport::TimeZone[@account.reporting_timezone]) || Time.zone
  end
end
