# #4260 — o nome do contato no WhatsApp, para o painel da conversa:
#   POST   { conversation_id }  acerta o nome quando é seguro; devolve o contato, `sugestao` e `anterior`
#   PATCH  { name }             "Usar este nome"
#   DELETE                      "Desfazer" a troca que o chat2you fez sozinho
# Só para quem pode editar o contato. A regra está em Whatsapp::NomeCerto e Whatsapp::NomeTrocado.
class Api::V1::Accounts::Contacts::NomeNoWhatsappController < Api::V1::Accounts::Contacts::BaseController
  before_action :authorize_contact_update

  def create
    @nome = Whatsapp::NomeNoPainel.new(contact: @contact, inbox: conversa&.inbox).perform
    render :show
  end

  def update
    Whatsapp::NomeTrocado.usar(@contact, params.require(:name).to_s.squish)
    mostrar
  end

  def destroy
    Whatsapp::NomeTrocado.desfazer(@contact)
    mostrar
  end

  private

  def mostrar
    @nome = { sugestao: nil, anterior: Whatsapp::NomeTrocado.a_desfazer(@contact) }
    render :show
  end

  def conversa
    return if params[:conversation_id].blank?

    @contact.conversations.find_by!(display_id: params[:conversation_id]).tap { |conversa| authorize conversa, :view? }
  end

  def authorize_contact_update
    authorize @contact, :update?
  end
end
