# O link do Direct na tela do canal (#4012, parte "Trazer conversas").
#
# GET  inboxes/:inbox_id/instagram_link          → o endereço, a mensagem de quem chega por ele e quantos já chegaram. O link
#      nasce na primeira vez que a tela abre.
# PUT  inboxes/:inbox_id/instagram_link          mensagem → guarda a mensagem de boas-vindas
# POST inboxes/:inbox_id/instagram_link/copiado  arroba → alguém copiou o link ou baixou o QR Code: guarda o @ que foi junto
# POST inboxes/:inbox_id/instagram_link/trocado  arroba → o dono já trocou o link antigo pelo novo
#
# Ver e copiar: quem vê a tela do canal. Mudar: `inbox_manage`. Só com a flag da conta e em caixa do Instagram; fora disso, 404.
class Api::V1::Accounts::Inboxes::InstagramLinkController < Api::V1::Accounts::BaseController
  AUDIT_ACTION = 'instagram_direct_link'.freeze

  before_action :fetch_inbox

  def show
    render json: link.na_tela
  end

  def update
    link.salvar!(params.permit(:mensagem)[:mensagem])
    auditar!
    render json: link.na_tela
  end

  def copiado
    link.copiado!(params[:arroba])
    head :no_content
  end

  def trocado
    link.trocado!(params[:arroba])
    render json: link.na_tela
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, action_name.in?(%w[show copiado]) ? :settings? : :update?
    head :not_found unless @inbox.instagram_direct? && Instagram::Portas::Perguntas.ligada?(Current.account)
  end

  def link
    @link ||= Instagram::Portas::Link.new(@inbox)
  end

  def auditar!
    Audited.audit_class.create!(auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
                                audited_changes: { 'inbox_id' => @inbox.id, 'action' => 'message' })
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end
end
