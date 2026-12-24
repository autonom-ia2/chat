# Vender na conversa (#4010): o "Começar a vender" que não deu na hora. O servidor tenta sozinho, por cerca de uma hora, e a dona vê em Seus
# posts quando começar. O post e quem pode mudar são conferidos a cada tentativa, como nas rotas (SeusPostsCuidadoController e
# Crm::MetaAdsCuidadoController).
#
# Para quando já vende o que ela pediu, quando alguém mexeu no cuidado depois do pedido e quando o motivo não passa sozinho (Painel::Error).
class Crm::MetaAds::ComentariosIa::Venda::ComecarJob < ApplicationJob
  # A Meta não respondeu: ainda não se sabe se o post é deste perfil.
  class MetaFora < StandardError; end

  COMENTARIOS = Crm::MetaAds::ComentariosIa

  queue_as :medium
  # O texto da dona não vai para o log.
  self.log_arguments = false
  retry_on StandardError, wait: :polynomially_longer, attempts: 8 do |job, erro|
    Rails.logger.warn("[comentarios_ia] venda: nao comecou account_user=#{job.arguments.first} erro=#{erro.class.name}")
  end
  discard_on COMENTARIOS::Painel::Error, Pundit::NotAuthorizedError, ActiveRecord::RecordNotFound

  # alvo: { 'kind' => 'post', 'perfil', 'post_id' } ou { 'kind' => 'ad', 'ad_id' }.
  # pedido: { sells_text:, entry:, antes: (a impressão do cuidado quando ela tocou, Comecar.impressao), auditoria: (o nome da ação na
  # Auditoria) }.
  # cuidado: os campos de Painel#salvar!, quando o mesmo toque começa a responder os comentários.
  def perform(account_user_id, alvo, pedido, cuidado = nil)
    @account_user = AccountUser.find(account_user_id)
    @account = @account_user.account
    # As policies e a Auditoria leem quem age daqui.
    Current.user = @account_user.user
    Current.account = @account
    Current.account_user = @account_user
    comecar(alvo, pedido, cuidado)
  ensure
    Current.reset
  end

  private

  def comecar(alvo, pedido, cuidado)
    painel = alvo['kind'] == 'post' ? do_post(alvo) : do_anuncio(alvo)
    antes = painel.cuidado
    return if COMENTARIOS::Venda::Comecar.impressao(antes) != pedido[:antes] || ja_vende?(antes, pedido[:sells_text])

    acao = antes&.selling_since ? 'sale_change' : 'sale_start'

    ligar = proc { painel.salvar!(**cuidado, user: @account_user.user) } if cuidado
    COMENTARIOS::Venda::Comecar.new(painel: painel, account_user: @account_user)
                               .call(sells_text: pedido[:sells_text], mostrado: pedido[:entry], se_ainda: pedido[:antes], &ligar)
    auditar(alvo, pedido[:auditoria], acao)
  end

  def ja_vende?(cuidado, texto)
    cuidado.present? && cuidado.status == 'on' && cuidado.selling_since.present? && cuidado.sells_text == texto.strip
  end

  def contexto
    @contexto ||= { user: @account_user.user, account: @account, account_user: @account_user }
  end

  def do_post(alvo)
    canal = SeusPosts::Perfil.achar(@account, alvo['perfil']) || raise(ActiveRecord::RecordNotFound)
    conferir!(:seus_posts, :manage?, [canal.inbox])
    leitura = SeusPosts::Leitura.new(account: @account, perfil: alvo['perfil'], days: SeusPosts::Leitura::DIAS.last, viewer: contexto)
    lido = leitura.post(alvo['post_id']) || raise(ActiveRecord::RecordNotFound)
    raise MetaFora unless lido[:status] == 'ok'

    completo = alvo.merge('networks' => [SeusPosts::Perfil.rede(canal)], 'inbox_id' => canal.inbox.id)
    painel(completo, COMENTARIOS::Fonte.post(canal, alvo['post_id']))
  end

  def do_anuncio(alvo)
    connection = Crm::MetaAdsConnection.active.find_by!(account_id: @account.id)
    anuncio = COMENTARIOS::Anuncio.ler(connection, alvo['ad_id'])
    raise ActiveRecord::RecordNotFound if anuncio.nil? || anuncio.redes.empty?

    conferir!(::Crm::MetaAdsConnection, :update?, anuncio.redes.values.pluck(:inbox))
    painel(anuncio.alvo, COMENTARIOS::Fonte.anuncio(anuncio, anuncio.redes.keys))
  end

  # As mesmas guardas da rota: a chave de mudar o cuidado e ver as caixas dele.
  def conferir!(recurso, chave, inboxes)
    Pundit.authorize(contexto, recurso, chave)
    caixas = inboxes.map { |inbox| SeusPosts::Caixa.new(inbox: inbox, viewer: contexto) }
    raise Pundit::NotAuthorizedError unless caixas.all?(&:ve?)
  end

  def painel(alvo, fonte)
    COMENTARIOS::Painel.new(account: @account, alvo: alvo, fonte: fonte, conversation_access: COMENTARIOS::Fonte::NAO_VE_CONVERSA,
                            viewer: @account_user.user)
  end

  def auditar(alvo, auditoria, acao)
    Audited.audit_class.create!(auditable: @account, user: @account_user.user, action: auditoria,
                                audited_changes: alvo.slice('perfil', 'post_id', 'ad_id').merge('action' => acao, 'status' => 'on'))
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
  end
end
