# #4148 — por que o agente passou a pergunta sobre o seguro, e o botão que resolve (Carteira::ComAEquipe). GET: o estado da faixa, ou
# `{ seguro_com_a_equipe: null }`. POST: um toque (`acao`), com o `evento` que a tela mostrava; responde o estado novo. POST
# clientes (o termo pode ser um CPF, que não vai no endereço) e GET arquivos: o que as duas janelas mostram.
#
# Como nas rotas da carteira: sem ela, 404; e só para quem pode editar a pessoa. A recusa é 422 com `error`, e nunca repete o que foi escrito.
class Api::V1::Accounts::Conversations::SeguroComAEquipeController < Api::V1::Accounts::Conversations::BaseController
  EQUIPE = ::Carteira::ComAEquipe

  before_action :exigir_carteira
  before_action :exigir_que_edite

  rescue_from CustomExceptions::CarteiraRecusa, with: :render_error_response

  def show
    responder
  end

  def create
    EQUIPE::Resolver.new(@conversation, user: Current.user, evento: params[:evento]).call(params[:acao].to_s, dados)
    responder
  end

  def clientes
    parecidos = EQUIPE.ultimo(@conversation)&.metadata.to_h['parecidos']
    achados = EQUIPE::Clientes.new(@conversation).buscar(params[:termo].to_s.strip, parecidos: parecidos || [])
    render json: { clientes: achados[:clientes].map { |cliente| do_cliente(cliente) }, haMais: achados[:ha_mais] }
  end

  def arquivos
    render json: { arquivos: EQUIPE::PdfDaConversa.new(@conversation, user: Current.user).para_escolher }
  end

  private

  def exigir_carteira
    head :not_found unless ::Carteira::Acesso.liberada?(Current.account)
  end

  def exigir_que_edite
    authorize @conversation.contact, :update?
  end

  def responder
    render json: { seguroComAEquipe: EQUIPE::Estado.new(@conversation.reload).call }
  end

  def dados
    { 'arquivo' => params[:arquivo], 'anexo_id' => params[:anexoId], 'cliente' => params[:cliente], 'documento' => params[:documento],
      'visto' => params[:visto],
      'campos' => params.fetch(:campos, {}).permit(*EQUIPE::SeguroLido::CAMPOS.keys).to_h }
  end

  def do_cliente(cliente)
    { id: cliente.ref, nome: cliente.dono.name, foto: cliente.dono.avatar_url, empresa: cliente.empresa?, faltaDocumento: cliente.documento.nil?,
      finalDoDocumento: cliente.documento&.last(EQUIPE::Clientes::FINAL), soDaConversa: cliente.so_da_conversa?,
      seguro: EQUIPE.do_seguro(cliente.apolices.first), apoliceId: cliente.apolices.first.id }
  end
end
