module Enterprise::Audit::Inbox
  extend ActiveSupport::Concern

  included do
    audited associated_with: :account, on: [:create, :update]
  end

  # #3717: quem conectou o canal e quando, lido do histórico de auditoria (a criação da caixa), sem coluna nova.
  # Nil quando o histórico não diz quem foi: caixa de antes do histórico ou criada sem pessoa (o retorno do login do
  # Instagram, até a #3717). Quem não está mais na conta (saiu ou foi apagado) vem sem nome, nunca com um inventado.
  def quem_conectou
    criacao = audits.where(action: 'create').order(:id).first
    return if criacao&.user_id.blank? || criacao.user_type != 'User'

    na_equipe = account.account_users.exists?(user_id: criacao.user_id)
    { em: criacao.created_at, nome: (criacao.user&.available_name if na_equipe), na_equipe: na_equipe }
  end
end
