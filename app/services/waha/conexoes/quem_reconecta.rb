# Como cada pessoa reconecta o WhatsApp de uma caixa (#3326), para a faixa da lista e para o e-mail:
# - `gestor`: administrador ou função que gerencia caixas, pela aba de conexão;
# - `convite`: quem recebeu a caixa por convite, pela tela do convite;
# - `membro`: membro da caixa, pela mesma tela (Waha::Conexoes::RegraDoMembro);
# - nil: não reconecta. A tela diz a quem pedir.
class Waha::Conexoes::QuemReconecta
  GESTOR = 'gestor'.freeze
  CONVITE = 'convite'.freeze
  MEMBRO = 'membro'.freeze
  NOMES = 2

  def initialize(inbox)
    @inbox = inbox
  end

  def caminho(user, account_user)
    return if account_user.nil?
    return GESTOR if account_user.permission_granted?('inbox_manage')
    return CONVITE if convidado?(user)

    MEMBRO if Waha::Conexoes::RegraDoMembro.new(@inbox, user).pode?
  end

  # Até dois nomes de administradores da conta. O usuário técnico das integrações não é gente a quem pedir.
  def a_quem_pedir
    @a_quem_pedir ||= @inbox.account.account_users.human.administrator.joins(:user).where.not(users: { confirmed_at: nil })
                            .order(:id).limit(NOMES).pluck('users.name')
  end

  private

  def convidado?(user)
    convite = @inbox.channel.additional_attributes.to_h['autonomia_invite_connection'].to_h
    convite['user_id'].to_i == user.id
  end
end
