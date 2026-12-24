# IA cuida dos comentários (#2212, B1) num post do Seus posts. O contrato está em docs/audit/2026-10-30-2212-contrato-api.md.
#
# GET  seus_posts/cuidados                              → { cuidados: [{ post_id, care, network, results }] }: o selo
#      "Cuidando" e a faixa da lista, só os do perfil (?perfil=).
# PUT  seus_posts/cuidados                              status → "Pausar todos" / "Retomar todos" do perfil; a lista.
# GET  seus_posts/posts/:post_id/cuidado                → o Painel (Crm::MetaAds::ComentariosIa::Painel).
# GET  seus_posts/posts/:post_id/cuidado/post           → o post da tela de cuidar (#2520): { perfil, status,
#      can_manage, post }, sem os comentários, com as guardas do cuidado (a tela não pede seus_posts_comentarios).
# GET  seus_posts/posts/:post_id/resumo                 → "O que tem nos comentários" (Resumo): só o que o código conta,
#      sem IA (#2454): { status, waiting, private_window }.
#      Ver: administrador ou `posts_view`.
# PUT  seus_posts/posts/:post_id/cuidado                message, para_quem, phrases[], status → o Painel.
#      Com a IA escrevendo (#2458), também temas[], assunto_proibido e tom do passo 2. Onde e quem responde (#3306):
#      modes[] ('comment', 'private') e agent_id (nulo: o agente da caixa); só no comentário, sem message nem para_quem.
#      Como o privado chega (#3306, ComoEntregaOPrivado): delivery, invite_text, path_texts, button e file.
# POST seus_posts/posts/:post_id/cuidado/previa         para_quem → os exemplos do passo "como fica" (Previa).
#      Com a escrita (#2458), também assunto_proibido e tom: o que a IA escreveria. Com modes[] e agent_id (#3306), o
#      exemplo da resposta no comentário (`publico`). Com delivery 'followers', a IA escreve só a frase do comentário. Com
#      invite_text, button e file, o privado que aparece é o que cabe com eles.
# POST seus_posts/posts/:post_id/cuidado/rascunho       → o começo da mensagem do passo 1, escrito pela IA a partir da
#      legenda do post lida na Meta (Rascunho; uma vez por legenda). { status: 'ready', message } | 'no_offer' |
#      'no_caption'; a IA fora do ar é 422 `ai_unavailable`.
# POST seus_posts/posts/:post_id/cuidado/foto           → "O que eu vi na foto" do passo 1 (#2454, flag
#      meta_ads_comentarios_ia): a Foto lê a foto do post uma vez, só depois do clique. { status: 'ready', text,
#      corrected } | 'no_image' | 'no_credential' (a conta sem a chave dela) | 'unavailable' (IA ou Meta fora do ar),
#      sempre 200.
# PUT  seus_posts/posts/:post_id/cuidado/foto           correction → a correção do dono, que vale no lugar da leitura.
#      Sem a chave `correction`, 422 `missing_correction`; `correction: ""` volta para a leitura da IA.
# POST seus_posts/posts/:post_id/cuidado/ler_antigos    → "Ler e mandar" (uma vez por cuidado ligado).
# POST seus_posts/posts/:post_id/cuidado/agente(/ensaio) → criar o agente que só responde comentários (#3306,
#      CriaAgenteDeComentarios).
# PUT e DELETE seus_posts/posts/:post_id/cuidado/venda, e POST …/venda/exemplo → vender na conversa (#4010, VendeNaConversa).
#      Mudar: administrador ou `posts_manage`.
#
# As mesmas guardas do post (SeusPostsComentariosController): ?perfil=, ver a caixa do perfil e o post ser do perfil
# (inclusive no GET do painel, que o pai pula). As flags são a régua única do cuidado (#2520): `seus_posts` (a tela),
# `meta_ads_comentarios_ia` e a dos comentários da rede do perfil, a mesma do webhook e do motor; a
# `seus_posts_comentarios` é só a do post por dentro (ver e responder ali), não do cuidado. A chave de mudar vem antes de
# conferir o post: quem só vê recebe 403 sem chamada à Meta. Prévia com a IA fora do ar: 422 `ai_unavailable`.
# O texto do dono vai só em `message` e `para_quem`; o dos comentários só na resposta, nunca gravado. Ligar, pausar,
# mudar e "Ler e mandar" ficam na Auditoria da conta, sem texto.
class Api::V1::Accounts::SeusPostsCuidadoController < Api::V1::Accounts::SeusPostsComentariosController
  include QuemRespondeOsComentarios
  include ComoEntregaOPrivado
  include MandaOPrivadoDoAgente

  AUDIT_ACTION = 'seus_posts_comment_care'.freeze
  AI_UNAVAILABLE = 'ai_unavailable'.freeze
  FLAGS = ['seus_posts', Crm::MetaAds::ComentariosIa::Cuidar::FLAG].freeze
  REDE_FLAGS = Crm::MetaAds::ComentariosIa::Anuncio::FLAGS

  # O pai confere a chave de mudar em todas as escritas e pula o post no `show`. Aqui as duas voltam na ordem certa: a
  # chave antes de ler o post na Meta, e o post em toda ação de um post (o painel também).
  # A flag da rede (#2520) vem logo depois de achar o canal (load_canal do pai), antes das guardas da caixa e da chave
  # de mudar: sem ela, 404, sem dizer que o recurso existe. A guarda de papel do pai (posts_view) roda antes. Pausar
  # passa sem ela: não escreve na Meta, e o cuidado ligado antes de a flag sair não fica sem como parar.
  skip_before_action :ensure_manage, :ensure_inbox_member, :load_post
  before_action :ensure_flag_da_rede, unless: :pausando?
  before_action :ensure_inbox_member
  # rubocop:disable Rails/LexicallyScopedActionFilter -- as que faltam aqui vêm do MandaOPrivadoDoAgente e do VendeNaConversa
  before_action :ensure_manage, only: [:update, :previa, :rascunho, :foto, :corrigir_foto, :ler_antigos, :mudar_todos, :mandar_privado,
                                       :mandar_de_novo, :mandar_a_quem_pediu, :promessa, :vender, :parar_de_vender, :exemplo_da_venda]
  # rubocop:enable Rails/LexicallyScopedActionFilter
  # Aqui, e não no topo: as guardas dela (a chave de criar agente e a de mudar) entram antes de ler o post na Meta.
  include CriaAgenteDeComentarios
  include VendeNaConversa

  # Parar de vender não lê o post: o apagado, ou o de antes dos 90 dias da lista, seguiria vendendo no Direct.
  before_action :load_post, except: [:cuidados, :mudar_todos, :ler_post], unless: -> { parando_de_vender? || deixar_para_depois? }
  skip_before_action :ensure_ids, only: [:cuidados, :mudar_todos]

  rescue_from Crm::MetaAds::ComentariosIa::Painel::Error, with: :render_error

  def ler_post
    lido = leitura.post(post_id)
    return render_error_code('post_not_found') if lido.nil?

    base = { perfil: perfil, status: lido[:status], can_manage: manage? }
    render json: lido[:status] == 'ok' ? base.merge(post: lido[:post]) : base
  end

  def cuidados
    cares = cuidados_do_perfil.to_a
    resultados = Crm::MetaAds::ComentariosIa::Painel.resultados(Current.account, cares, Current.user)
    render json: { cuidados: cares.map { |care| item_da_lista(care, resultados.fetch(care.id)) } }
  end

  def mudar_todos
    status = cuidado_params[:status].to_s
    return render_error_code('invalid_status') unless Crm::MetaAds::ComentariosIa::Painel::STATUSES.include?(status)

    mudados = mudar_status!(status)
    # #2520: "Retomar todos" no Facebook assina o `feed` da Página, como ligar um cuidado.
    mudados.each { |care| Crm::MetaAds::ComentariosIa::AssinarFeedJob.para!(care) } if status == 'on'
    audit_all!(status, mudados.map(&:target_id))
    cuidados
  end

  def show
    render json: para_quem_ve(com_a_venda(painel.payload, pode_mudar: manage?), pode_mudar: manage?)
  end

  def resumo
    render json: Crm::MetaAds::ComentariosIa::Resumo.new(account: Current.account, alvo: alvo, fonte: fonte).call
  end

  def update
    salvar_o_cuidado!
    audit_care!('save')
    render_o_painel
  end

  def previa
    para_quem = texto(:para_quem)
    return render_error_code('invalid_para_quem') unless para_quem_da_previa?(para_quem)

    resultado = Crm::MetaAds::ComentariosIa::Previa.new(account: Current.account, fonte: fonte, para_quem: para_quem,
                                                        base: painel.cuidado, escrita: escrita_da_previa,
                                                        quem: quem_responde.merge(como_entrega)).call
    # A tela trata qualquer resposta de erro como "não deu para ler": só a prévia pronta vai como prévia.
    return render_error_code(resultado[:status]) unless resultado[:status] == 'ready'

    render json: resultado
  end

  def rascunho
    resultado = Crm::MetaAds::ComentariosIa::Rascunho.new(account: Current.account, target_kind: 'post', target_id: post_id,
                                                          legenda: @post_lido.to_h[:text]).call
    return render_error_code(AI_UNAVAILABLE) if resultado[:status] == AI_UNAVAILABLE

    render json: resultado
  end

  def foto
    render json: fonte.foto&.ler || { status: 'no_image' }
  end

  # A chave `correction` é obrigatória: sem ela, 422, sem mexer em nada. Apagar a correção só com `correction: ""`.
  def corrigir_foto
    return render_error_code('missing_correction') unless params.key?(:correction)

    correcao = texto(:correction)
    return render_error_code('invalid_correction') if correcao.strip.length > Crm::MetaAdsPostReading::TEXT_LIMIT

    render json: fonte.foto&.corrigir!(correcao, user: Current.user) || { status: 'no_image' }
  end

  def ler_antigos
    painel.ler_antigos!
    audit_care!('read_old')
    render json: { queued: true }
  end

  private

  def ensure_flags
    head :not_found unless FLAGS.all? { |flag| Current.account.feature_enabled?(flag) }
  end

  def salvar_o_cuidado!
    painel.salvar!(**campos_do_cuidado, user: Current.user)
  end

  def campos_do_cuidado
    { message: texto(:message), para_quem: texto(:para_quem), phrases: frases, status: cuidado_params[:status].to_s, escrita: escrita,
      quem: quem_responde.merge(como_entrega) }
  end

  def render_o_painel
    render json: com_a_venda(painel.payload, pode_mudar: true)
  end

  # Parar de vender também passa sem a flag da rede, como pausar.
  def pausando?
    return true if parando_de_vender?

    %w[update mudar_todos].include?(action_name) && cuidado_params[:status].to_s == 'paused'
  end

  # A rede do perfil só se sabe depois de achar o canal (load_canal).
  def ensure_flag_da_rede
    head :not_found unless Current.account.feature_enabled?(REDE_FLAGS.fetch(SeusPosts::Perfil.rede(@canal)))
  end

  def painel
    @painel ||= Crm::MetaAds::ComentariosIa::Painel.new(account: Current.account, alvo: alvo, fonte: fonte,
                                                        conversation_access: method(:conversa_visivel?), viewer: Current.user)
  end

  def fonte
    @fonte ||= Crm::MetaAds::ComentariosIa::Fonte.post(@canal, post_id)
  end

  def alvo
    { 'kind' => 'post', 'perfil' => SeusPosts::Perfil.id_do(@canal), 'post_id' => post_id, 'networks' => [SeusPosts::Perfil.rede(@canal)],
      'inbox_id' => @canal.inbox.id }
  end

  def cuidados_do_perfil
    Crm::MetaAdsCommentCare.where(account_id: Current.account.id, target_kind: 'post', inbox_id: @canal.inbox.id).order(:id)
  end

  def load_para_parar
    render_error_code('post_not_found') unless @havia_pedido || cuidados_do_perfil.exists?(target_id: post_id)
  end

  def item_da_lista(care, resultados)
    item = { post_id: care.target_id, care: care.status, network: care.network, modes: care.modes, results: resultados }
    care.selling_since ? item.merge(selling: true) : item
  end

  def cuidado_params
    @cuidado_params ||= params.permit(:status, :message, :para_quem, :correction, :assunto_proibido, :tom, :agent_id,
                                      phrases: [], temas: [], modes: [])
  end

  # Só texto: lista ou objeto virariam outro texto no `to_s` (#2327). O que chegou e os strong params tiraram veio
  # na forma errada: recusa, em vez de seguir com vazio.
  def texto(campo)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, "invalid_#{campo}" if params.key?(campo) && !cuidado_params.key?(campo)

    cuidado_params[campo].to_s
  end

  def frases
    value = cuidado_params[:phrases]
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_phrases' unless value.is_a?(Array) && value.all?(String)

    value
  end

  # #2458: o passo 2 com a escrita, só os campos que vieram (pausar e retomar não mexem neles). Os temas, só lista de
  # textos. Sem a flag, o passo 2 nem é lido: o pedido de antes não ganha um 422 novo.
  def escrita
    return {} unless Crm::MetaAds::ComentariosIa::Escrita.ligada?(Current.account)

    temas = cuidado_params[:temas]
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_temas' if params.key?(:temas) && !(temas.is_a?(Array) && temas.all?(String))

    campos = %i[assunto_proibido tom].select { |campo| params.key?(campo) }.index_with { |campo| texto(campo) }
    params.key?(:temas) ? campos.merge(temas: temas) : campos
  end

  # Tudo de uma vez, numa transação: o status muda sem regravar o resto (um cuidado antigo que não passaria na validação
  # de hoje não trava os outros). Pausar vale para todos. Voltar a cuidar só liga o cuidado que passa na validação de
  # hoje: o que não passa fica pausado, e a lista devolvida mostra isso post a post. Religado, recomeça a contar daqui
  # (Painel#religar!). Devolve os cuidados mudados (com o status novo quando religados), para a Auditoria e o feed.
  def mudar_status!(status)
    Crm::MetaAdsCommentCare.transaction do
      mudados = cuidados_do_perfil.where.not(status: status).includes(:account).lock.to_a.each { |care| care.status = status }
      mudados = mudados.select(&:valid?) if status == 'on'
      religados = status == 'on' ? { started_at: Time.current, read_old_at: nil } : {}
      # Pelo model, e não por SQL: é assim que o Desfazer do Guia vê a mudança (#4085).
      mudados.each { |care| care.tap { |novo| novo.assign_attributes(religados) }.save!(validate: false) }
    end
  end

  def audit_all!(status, post_ids)
    Audited.audit_class.create!(
      auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
      audited_changes: { 'network' => SeusPosts::Perfil.rede(@canal), 'perfil' => SeusPosts::Perfil.id_do(@canal), 'post_ids' => post_ids,
                         'action' => 'all', 'status' => status }
    )
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end

  def audit_care!(action)
    Audited.audit_class.create!(
      auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
      audited_changes: { 'network' => SeusPosts::Perfil.rede(@canal), 'perfil' => SeusPosts::Perfil.id_do(@canal), 'post_id' => post_id,
                         'action' => action, 'status' => painel.cuidado&.status }
    )
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end
end
