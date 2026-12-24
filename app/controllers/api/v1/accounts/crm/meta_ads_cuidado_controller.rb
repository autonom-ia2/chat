# IA cuida dos comentários (#2212, B2) de um anúncio. A mesma tela e o mesmo Painel do post (B1,
# SeusPostsCuidadoController); muda o alvo. O contrato está em docs/audit/2026-10-30-2212-contrato-api.md.
#
# GET  meta_ads_connection/cuidados                     → { cuidados: [{ ad_id, care }] }: o estado do cuidado de cada
#      anúncio (só banco), para o selo "Cuidando" no detalhe do anúncio.
# GET  meta_ads_connection/ads/:ad_id/cuidado           → o Painel (Crm::MetaAds::ComentariosIa::Painel), `inbox_id` e `ad`
#      (#3306), o nome e a imagem do anúncio guardados no banco.
# GET  meta_ads_connection/ads/:ad_id/resumo            → "O que tem nos comentários" (Resumo): só o que o código conta,
#      sem IA (#2454): { status, waiting, private_window }.
#      Ver: administrador ou `meta_ads_view`.
# PUT  meta_ads_connection/ads/:ad_id/cuidado           message, para_quem, phrases[], status → o Painel.
#      Com a IA escrevendo (#2458), também temas[], assunto_proibido e tom do passo 2. Onde e quem responde (#3306):
#      modes[] ('comment', 'private') e agent_id (nulo: o agente da caixa); só no comentário, sem message nem para_quem.
#      Como o privado chega (#3306, ComoEntregaOPrivado): delivery, invite_text, path_texts, button e file.
# POST meta_ads_connection/ads/:ad_id/cuidado/previa    para_quem → os exemplos do passo "como fica" (Previa).
#      Com a escrita (#2458), também assunto_proibido e tom: o que a IA escreveria. Com modes[] e agent_id (#3306), o
#      exemplo da resposta no comentário (`publico`). Com delivery 'followers', a IA escreve só a frase do comentário. Com
#      invite_text, button e file, o privado que aparece é o que cabe com eles.
# POST meta_ads_connection/ads/:ad_id/cuidado/foto      → "O que eu vi na foto" do passo 1 (#2454, flag
#      meta_ads_comentarios_ia), do post do criativo; o mesmo contrato do post do Seus posts.
# PUT  meta_ads_connection/ads/:ad_id/cuidado/foto      correction → a correção do dono. Sem a chave `correction`, 422
#      `missing_correction`; `correction: ""` volta para a leitura da IA.
# POST meta_ads_connection/ads/:ad_id/cuidado/ler_antigos → "Ler e mandar" (uma vez por cuidado ligado).
# POST meta_ads_connection/ads/:ad_id/cuidado/agente(/ensaio) → criar o agente que só responde comentários (#3306,
#      CriaAgenteDeComentarios).
# PUT e DELETE meta_ads_connection/ads/:ad_id/cuidado/venda → vender na conversa (#4010, VendeNaConversa).
#      Mudar: administrador ou `meta_ads_manage`.
#
# As guardas das abas de comentários do anúncio (#2196, #2197): a dos comentários de ao menos uma rede e
# `meta_ads_comentarios_ia` (404 sem elas: nada aqui chama a Meta; a gestão de Anúncios não entra, #2520); conexão ativa com conta de anúncios;
# anúncio dessa conta (senão 404). As redes do cuidado vêm do criativo (Anuncio): só as com post, flag e caixa na
# conta. Sem nenhuma, 422 `no_post` (o anúncio não aparece numa rede ligada) ou `no_inbox` (falta a caixa). Ler os
# comentários pede ver a caixa de TODAS as redes do anúncio (InboxPolicy#show?), não só de uma: o Painel junta as
# redes e o "Ler e mandar" age nas duas (decisão de 30/10: mais seguro). Sem ver, 403 `not_inbox_member`, antes de ler
# os comentários na Meta; o criativo já foi lido (uma vez só por chamada: é ele que diz as caixas, e a Fonte reusa a
# leitura).
#
# A prévia responde como no post: o que não está pronto vai como erro (422; `ai_unavailable` com a IA fora do ar), e a
# tela não mostra o passo "como fica" em branco com "Ligar" ativo.
#
# O texto do dono vai só em `message` e `para_quem`; o dos comentários só na resposta, nunca gravado. Ligar, pausar,
# mudar e "Ler e mandar" ficam na Auditoria da conta, sem texto.
class Api::V1::Accounts::Crm::MetaAdsCuidadoController < Api::V1::Accounts::Crm::BaseController
  include QuemRespondeOsComentarios
  include ComoEntregaOPrivado
  include MandaOPrivadoDoAgente

  AUDIT_ACTION = 'meta_ads_comment_care'.freeze
  FLAGS = [Crm::MetaAds::ComentariosIa::Cuidar::FLAG].freeze
  REDE_FLAGS = Crm::MetaAds::ComentariosIa::Anuncio::FLAGS.values.freeze
  STATUS = { 'ad_not_found' => :not_found, 'not_connected' => :not_found, 'not_inbox_member' => :forbidden,
             'agent_not_allowed' => :forbidden }.freeze

  before_action :ensure_flags
  before_action :ensure_view
  # rubocop:disable Rails/LexicallyScopedActionFilter -- as que faltam aqui vêm do MandaOPrivadoDoAgente e do VendeNaConversa
  before_action :ensure_manage, only: [:update, :previa, :foto, :corrigir_foto, :ler_antigos, :mandar_privado, :mandar_de_novo,
                                       :mandar_a_quem_pediu, :promessa, :vender, :parar_de_vender, :exemplo_da_venda]
  # rubocop:enable Rails/LexicallyScopedActionFilter
  # Aqui, e não no topo: as guardas dela (a chave de criar agente e a de mudar) entram antes de ler o anúncio na Meta.
  include CriaAgenteDeComentarios
  include VendeNaConversa

  before_action :load_connection, unless: :parando_de_vender?
  before_action :load_anuncio, except: [:cuidados], unless: -> { parando_de_vender? || deixar_para_depois? }

  rescue_from Crm::MetaAds::ComentariosIa::Painel::Error, Crm::MetaAds::AdManagement::Error, with: :render_error

  def cuidados
    estados = Crm::MetaAdsCommentCare.where(account_id: Current.account.id, target_kind: 'ad').pluck(:target_id, :status)
    render json: { cuidados: estados.map { |ad_id, care| { ad_id: ad_id, care: care } } }
  end

  def show
    render json: para_quem_ve(com_a_venda(payload, pode_mudar: policy.update?), pode_mudar: policy.update?)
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
    ligado = ->(flag) { Current.account.feature_enabled?(flag) }
    head :not_found unless FLAGS.all?(&ligado) && REDE_FLAGS.any?(&ligado)
  end

  def ensure_view
    render json: { error: 'forbidden' }, status: :forbidden unless policy.show?
  end

  def ensure_manage
    render json: { error: 'forbidden' }, status: :forbidden unless policy.update?
  end

  def policy
    @policy ||= Pundit.policy!(pundit_user, ::Crm::MetaAdsConnection)
  end

  def load_connection
    @connection = ::Crm::MetaAdsConnection.active.find_by(account_id: Current.account.id)
    render_error_code('not_connected') if @connection&.ad_account_id.blank?
  end

  # O id entra no caminho da Graph: só dígitos (o AdManagement recusa o resto, que vira `ad_not_found`).
  def load_anuncio
    @desde = Crm::MetaAds::ComentariosIa::LeituraEmPaginas.agora
    @anuncio = Crm::MetaAds::ComentariosIa::Anuncio.ler(@connection, params[:ad_id].to_s)
    return render_error_code('ad_not_found') if @anuncio.nil?
    return render_error_code(@anuncio.post? ? 'no_inbox' : 'no_post') if @anuncio.redes.empty?

    render_error_code('not_inbox_member') unless ve_as_caixas?(@anuncio)
  end

  def ve_as_caixas?(anuncio)
    anuncio.redes.values.all? { |rede| Pundit.policy!(pundit_user, rede[:inbox]).show? }
  end

  # Parar de vender não depende da Meta: sem a conexão ou sem o anúncio, vale o cuidado guardado, de uma caixa que a pessoa vê.
  def load_para_parar
    @connection = ::Crm::MetaAdsConnection.active.find_by(account_id: Current.account.id)
    @anuncio = anuncio_com_rede if @connection&.ad_account_id.present?
    caixa = painel.cuidado&.inbox
    render_error_code('not_inbox_member') if caixa && !Pundit.policy!(pundit_user, caixa).show?
  end

  def anuncio_com_rede
    anuncio = Crm::MetaAds::ComentariosIa::Anuncio.ler(@connection, params[:ad_id].to_s)
    anuncio if anuncio&.redes.present? && ve_as_caixas?(anuncio)
  rescue Crm::MetaAds::AdManagement::Error
    nil
  end

  def salvar_o_cuidado!
    painel.salvar!(**campos_do_cuidado, user: Current.user)
  end

  def campos_do_cuidado
    { message: texto(:message), para_quem: texto(:para_quem), phrases: frases, status: cuidado_params[:status].to_s, escrita: escrita,
      quem: quem_responde.merge(como_entrega) }
  end

  def render_o_painel
    return render json: { sale: { selling_since: nil } } if @anuncio.nil?

    render json: com_a_venda(payload, pode_mudar: true)
  end

  # O Painel e a caixa do "Ver na caixa": a do Instagram, por onde sai o privado, quando o anúncio roda nele.
  def payload
    rede = @anuncio.redes['instagram'] || @anuncio.redes.values.first
    painel.payload.merge(inbox_id: rede[:inbox].id, ad: nome_e_imagem)
  end

  def nome_e_imagem
    guardado = ::Crm::MetaAdObject.find_by(account_id: Current.account.id, meta_object_id: alvo['ad_id'])
    guardado && { name: guardado.name, image_url: guardado.image_path || guardado.thumbnail_url }
  end

  def painel
    @painel ||= Crm::MetaAds::ComentariosIa::Painel.new(account: Current.account, alvo: alvo, fonte: fonte,
                                                        conversation_access: method(:conversa_visivel?), viewer: Current.user)
  end

  def fonte
    @fonte ||= @anuncio && Crm::MetaAds::ComentariosIa::Fonte.anuncio(@anuncio, alvo['networks'], desde: @desde)
  end

  def alvo
    # Antes de o anúncio ser lido (VendeNaConversa#esquecer_o_pedido), só o id: não fica guardado, para não valer no lugar dele depois.
    @alvo ||= @anuncio&.alvo
    @alvo || { 'kind' => 'ad', 'ad_id' => params[:ad_id].to_s, 'networks' => [], 'post_ids' => [] }
  end

  # "Ver conversa" só para quem enxerga a conversa (em caixa com restrição, só as dela).
  def conversa_visivel?(conversation)
    Pundit.policy!(pundit_user, conversation).view?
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

  def render_error(error)
    render_error_code(error.code)
  end

  def render_error_code(code)
    render json: { error: code }, status: STATUS.fetch(code, :unprocessable_content)
  end

  def audit_care!(action)
    Audited.audit_class.create!(
      auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
      audited_changes: { 'networks' => alvo['networks'], 'ad_id' => alvo['ad_id'], 'action' => action, 'status' => painel.cuidado&.status }
    )
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end
end
