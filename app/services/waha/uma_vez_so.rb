# Por cima do Messages::MessageBuilder do Chatwoot (#4259): a mensagem do WhatsApp entra no painel uma vez só. O conector manda em
# `source_id` o id dela (#4262) e, quando fica sem resposta, manda de novo. A segunda recebe a que já existe, sem criar outra nem
# avisar ninguém.
#
# A trava é daquele id naquela caixa: dois pedidos ao mesmo tempo esperam um pelo outro, e as outras mensagens não esperam.
module Waha::UmaVezSo
  def perform
    return super if @params[:source_id].blank? || !do_conector?

    Message.transaction do
      travar!
      @message = Message.unscoped.find_by(inbox_id: @conversation.inbox_id, source_id: @params[:source_id].to_s) || super
    end
  end

  private

  def do_conector?
    inbox = @conversation.inbox
    @user.is_a?(User) && Waha::Trazidas::Oferta.caixa?(inbox) && Waha::Trazidas::Oferta.dono_id(inbox) == @user.id.to_s
  end

  def travar!
    chave = "waha/mensagem/#{@conversation.inbox_id}/#{@params[:source_id]}"
    Message.connection.execute(Message.sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtextextended(?, 0))', chave]))
  end
end
