# Vender na conversa (#4010): o "Começar a vender" que não deu na hora. O servidor tenta sozinho, por cerca de uma hora e meia, e o que
# aconteceu fica no Pedido: começou, ou não deu e por quê. O post e quem pode mudar são conferidos a cada tentativa, como nas rotas
# (SeusPostsCuidadoController e Crm::MetaAdsCuidadoController).
#
# Para quando ela pára de vender, muda o texto ou toca de novo (o Pedido deixa de ser este), quando já vende como ela pediu, quando alguém
# mexeu no cuidado depois do pedido e quando o motivo não passa sozinho (Painel::Error).
class Crm::MetaAds::ComentariosIa::Venda::ComecarJob < ApplicationJob
  # A Meta não respondeu: ainda não se sabe se o post é deste perfil.
  class MetaFora < StandardError; end

  COMENTARIOS = Crm::MetaAds::ComentariosIa

  queue_as :medium
  # O texto da dona não vai para o log.
  self.log_arguments = false
  retry_on StandardError, wait: :polynomially_longer, attempts: 8 do |job, erro|
    Rails.logger.warn("[comentarios_ia] venda: nao comecou account_user=#{job.arguments.first} erro=#{erro.class.name}")
    job.nao_deu!(COMENTARIOS::Venda::Pedido::DE_NOVO)
  end
  discard_on(COMENTARIOS::Painel::Error) { |job, erro| job.nao_deu!(erro.code) }
  discard_on(Pundit::NotAuthorizedError) { |job| job.nao_deu!('not_allowed') }
  discard_on(ActiveRecord::RecordNotFound) { |job| job.nao_deu!('post_not_found') }

  # alvo: { 'kind' => 'post', 'perfil', 'post_id' } ou { 'kind' => 'ad', 'ad_id' }.
  # pedido: { id: (o do Pedido), sells_text:, entry:, antes: (a impressão do cuidado quando ela tocou, Comecar.impressao), auditoria: (o nome
  # da ação na Auditoria) }.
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

  # O que as saídas acima anotam. Com a pessoa fora da conta, não há mais quem leia.
  def nao_deu!(motivo)
    account_user_id, alvo, pedido = arguments
    account = AccountUser.find_by(id: account_user_id)&.account
    COMENTARIOS::Venda::Pedido.new(account, alvo).nao_deu!(pedido[:id], motivo) if account
  end

  private

  def comecar(alvo, pedido, cuidado)
    meu = COMENTARIOS::Venda::Pedido.new(@account, alvo)
    return unless meu.vale?(pedido[:id])

    painel = alvo['kind'] == 'post' ? do_post(alvo) : do_anuncio(alvo)
    unless ja_feito?(painel.cuidado, pedido, cuidado)
      acao = painel.cuidado&.selling_since ? 'sale_change' : 'sale_start'
      vender(painel, meu, pedido, cuidado)
      auditar(alvo, pedido[:auditoria], acao)
    end
    meu.encerrar!(pedido[:id])
  end

  def vender(painel, meu, pedido, cuidado)
    ligar = proc { painel.salvar!(**cuidado, user: @account_user.user) } if cuidado
    ainda = ->(agora) { meu.vale?(pedido[:id]) && COMENTARIOS::Venda::Comecar.impressao(agora) == pedido[:antes] }
    COMENTARIOS::Venda::Comecar.new(painel: painel, account_user: @account_user)
                               .call(sells_text: pedido[:sells_text], mostrado: pedido[:entry], ainda: ainda, &ligar)
  end

  # Já vende este texto. Com campos do cuidado no pedido, só depois de alguém gravar: a tentativa anterior, ou uma mudança mais nova que ele.
  def ja_feito?(atual, pedido, cuidado)
    return false unless atual&.status == 'on' && atual.selling_since && atual.sells_text == pedido[:sells_text].strip

    cuidado.nil? || COMENTARIOS::Venda::Comecar.impressao(atual) != pedido[:antes]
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
