# == Schema Information
#
# Table name: conversas_fixadas
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  user_id         :bigint           not null
#
# Indexes
#
#  index_conversas_fixadas_on_account_id_and_user_id       (account_id,user_id)
#  index_conversas_fixadas_on_conversation_id              (conversation_id)
#  index_conversas_fixadas_on_user_id_and_conversation_id  (user_id,conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# A conversa que uma pessoa fixou no topo da lista dela (#3363). É de cada pessoa e não toca a conversa: não muda a linha
# dela, então não dispara automação, webhook, prazo nem distribuição. Também não dá acesso: a lista e as contagens
# continuam filtradas como antes, e a fixada que a pessoa não pode mais ler não aparece.
class ConversaFixada < ApplicationRecord
  self.table_name = 'conversas_fixadas'

  # Só o painel da própria pessoa ouve. Vai sem a conversa: a tela relê o que está fixado.
  EVENTO = 'conversas_fixadas.mudaram'.freeze

  belongs_to :account
  belongs_to :user
  belongs_to :conversation

  scope :da_pessoa, ->(user, account) { where(user_id: user.id, account_id: account.id) }

  # Os ids que a lista põe na frente. Só quando ela pede (`fixadas_primeiro`): o aplicativo, a API por token e o MCP, que
  # não pedem, recebem a ordem de sempre.
  def self.no_topo(pedido, user, account)
    return [] unless ActiveModel::Type::Boolean.new.cast(pedido) && user.is_a?(User)

    da_pessoa(user, account).pluck(:conversation_id)
  end

  # Fixar de novo não muda nada, nem com dois cliques ao mesmo tempo (índice único).
  def self.fixar!(user, conversation)
    create_or_find_by!(user: user, conversation: conversation) { |nova| nova.account = conversation.account }
  end

  def self.desafixar!(user, conversation)
    find_by(user: user, conversation: conversation)&.destroy!
  end
end
