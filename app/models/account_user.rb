# == Schema Information
#
# Table name: account_users
#
#  id                       :bigint           not null, primary key
#  accepts_calls            :boolean          default(TRUE), not null
#  accepts_conversations    :boolean          default(TRUE), not null
#  active_at                :datetime
#  ausente_ate              :datetime
#  auto_offline             :boolean          default(TRUE), not null
#  availability             :integer          default("online"), not null
#  integration              :boolean          default(FALSE), not null
#  role                     :integer          default("agent")
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint
#  agent_capacity_policy_id :bigint
#  custom_role_id           :bigint
#  inviter_id               :bigint
#  user_id                  :bigint
#
# Indexes
#
#  index_account_users_on_account_id                (account_id)
#  index_account_users_on_agent_capacity_policy_id  (agent_capacity_policy_id)
#  index_account_users_on_custom_role_id            (custom_role_id)
#  index_account_users_on_integration               (integration)
#  index_account_users_on_user_id                   (user_id)
#  uniq_user_id_per_account_id                      (account_id,user_id) UNIQUE
#

class AccountUser < ApplicationRecord
  include AvailabilityStatusable
  include AusenciaDaPessoa
  include ConexaoDoWhatsappSegueOAdministrador

  belongs_to :account
  belongs_to :user
  belongs_to :inviter, class_name: 'User', optional: true

  enum :role, { agent: 0, administrator: 1 }
  enum :availability, { online: 0, offline: 1, busy: 2 }

  accepts_nested_attributes_for :account

  # Integration members back Crm::IntegrationToken (integration: true). They must
  # never trigger agent lifecycle infra — presence, notification settings, the
  # AGENT_ADDED/REMOVED dispatch, or Agents::DestroyJob (plan B-T4).
  scope :human, -> { where(integration: false) }

  after_create_commit :notify_creation, :create_notification_setting, unless: :integration?
  after_destroy :notify_deletion, :remove_user_from_account, unless: :integration?
  after_destroy :apagar_o_que_o_guia_guardou
  after_destroy :desafixar_conversas
  after_destroy :apagar_avisos_de_venda
  after_destroy :remove_oauth_access
  after_destroy_commit :close_account_streams
  after_destroy_commit :encerrar_a_voz_do_guia
  after_save :update_presence_in_redis, if: :saved_change_to_availability?
  after_commit :invalidate_filtered_unread_count_visibility, on: [:create, :destroy]
  after_update_commit :invalidate_filtered_unread_count_visibility_update, if: :filtered_unread_count_visibility_changed?

  validates :user_id, uniqueness: { scope: :account_id }
  validate :accepts_conversations_or_calls

  def create_notification_setting
    setting = user.notification_settings.new(account_id: account.id)
    # #935 — o aviso urgente do Guia (D5) chega por e-mail e push; só administrador recebe.
    setting.selected_email_flags = [:email_conversation_assignment, :email_conversation_handoff_request, :email_guide_alert]
    setting.selected_push_flags = [:push_conversation_assignment, :push_conversation_handoff_request, :push_guide_alert]
    setting.save!
  end

  def remove_user_from_account
    ::Agents::DestroyJob.perform_later(account, user)
  end

  # An OAuth token works for one account, so it must stop working once the user leaves that account.
  def remove_oauth_access
    Doorkeeper::AccessToken.where(resource_owner_id: user_id, account_id: account_id).delete_all
    Doorkeeper::AccessGrant.where(resource_owner_id: user_id, account_id: account_id).delete_all
  end

  def permissions
    administrator? ? ['administrator'] : ['agent']
  end

  # Gate for modules that are admin-only by default (e.g. autonomia_manage, campaign_view).
  # OSS: administrators only. Enterprise extends it with custom role keys.
  def permission_granted?(_key)
    administrator?
  end

  def push_event_data
    {
      id: id,
      availability: availability,
      role: role,
      user_id: user_id
    }
  end

  private

  def notify_creation
    Rails.configuration.dispatcher.dispatch(AGENT_ADDED, Time.zone.now, account: account)
  end

  def notify_deletion
    Rails.configuration.dispatcher.dispatch(AGENT_REMOVED, Time.zone.now, account: account)
  end

  # Quem sai da conta leva o que o Guia guardou dela ali (#933): as anotações
  # pessoais e as conversas. O que ela anotou para a corretora fica.
  def apagar_o_que_o_guia_guardou
    # Sem pessoa, `user_id` nulo casaria com as anotações da corretora.
    return if user_id.nil?

    ::Autonomia::Guide::Memoria.pessoais(account_id, user_id).delete_all
    ::Autonomia::Guide::Conversa.de(account_id, user_id).delete_all
  end

  # Quem sai da conta no meio de uma conversa por voz com o Guia (#4086): a voz acaba, e a conta para de pagar.
  def encerrar_a_voz_do_guia
    abertas = ::Autonomia::Guide::SessaoDeVoz.de(account_id, user_id).abertas
    ids = abertas.pluck(:id)
    ::Autonomia::Guide::SessaoDeVoz.tirar_do_ar(abertas, motivo: 'saiu_da_conta')
    ids.each { |id| ::Autonomia::Guide::EncerrarVozJob.perform_later(id) }
  end

  # Quem sai da conta não deixa conversa fixada nela (#3363): se voltar um dia, começa sem nenhuma.
  def desafixar_conversas
    ::ConversaFixada.where(account_id: account_id, user_id: user_id).delete_all
  end

  # O WhatsApp em que ela pediu para ser avisada das vendas (#4010) não fica na conta de onde ela saiu.
  def apagar_avisos_de_venda
    ::Crm::MetaAdsSaleAlert.where(account_id: account_id, user_id: user_id).delete_all
  end

  def close_account_streams
    ActionCable.server.broadcast(RoomChannel.account_user_stream(account_id, user_id), { event: 'account_user.removed' })
  end

  def update_presence_in_redis
    OnlineStatusTracker.set_status(account.id, user.id, availability)
  end

  def filtered_unread_count_visibility_changed?
    previous_changes.key?('role') || previous_changes.key?('custom_role_id')
  end

  def invalidate_filtered_unread_count_visibility
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).user_visibility_changed!(user_id: user_id)
  end

  def invalidate_filtered_unread_count_visibility_update
    dispatch_account_cache_invalidated if invalidate_filtered_unread_count_visibility
  end

  def dispatch_account_cache_invalidated
    Rails.configuration.dispatcher.dispatch(ACCOUNT_CACHE_INVALIDATED, Time.zone.now, account: account, cache_keys: account.cache_keys)
  end

  def accepts_conversations_or_calls
    return if accepts_conversations || accepts_calls

    errors.add(:base, I18n.t('errors.account_user.no_work_preference'))
  end
end

AccountUser.prepend_mod_with('AccountUser')
AccountUser.include_mod_with('Audit::AccountUser')
AccountUser.include_mod_with('Concerns::AccountUser')
