# #3363 — fixa (POST) e desafixa (DELETE) a conversa no topo da lista de quem pede. Não muda a conversa nem a lista de
# mais ninguém.
class Api::V1::Accounts::Conversations::FixarController < Api::V1::Accounts::Conversations::BaseController
  def create
    ConversaFixada.fixar!(Current.user, @conversation)
    avisar_a_pessoa
  end

  def destroy
    ConversaFixada.desafixar!(Current.user, @conversation)
    avisar_a_pessoa
  end

  private

  # Só arruma a lista da própria pessoa: quem só lê a conversa (view?, #1800) também fixa.
  def reading?
    true
  end

  # A outra tela da mesma pessoa, em outra aba ou computador, acompanha.
  def avisar_a_pessoa
    ActionCableBroadcastJob.perform_later([Current.user.pubsub_token], ConversaFixada::EVENTO, { account_id: Current.account.id })
    head :ok
  end
end
