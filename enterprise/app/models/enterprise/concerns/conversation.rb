module Enterprise::Concerns::Conversation
  extend ActiveSupport::Concern
  include ConversationMonitors::ConversationTracking

  included do
    belongs_to :sla_policy, optional: true
    has_one :applied_sla, dependent: :destroy_async
    has_many :sla_events, dependent: :destroy_async
    has_many :calls, dependent: :destroy_async
    has_many :captain_responses, class_name: 'Captain::AssistantResponse', dependent: :nullify, as: :documentable
    has_many :captain_faq_observations, class_name: 'Captain::FaqObservation', dependent: :delete_all
    has_many :conversation_outcomes, dependent: :destroy_async
    has_many :monitor_automation_deliveries, class_name: 'ConversationMonitors::AutomationDelivery', dependent: :delete_all
    scope :with_sla_applicable_contact, -> { left_joins(:contact).where(contacts: { blocked: [false, nil] }) }

    store_accessor :additional_attributes, :auto_translate_disabled
    validates :auto_translate_disabled, inclusion: { in: [true, false] }, allow_nil: true

    before_validation :validate_sla_policy, if: -> { sla_policy_id_changed? }
    around_save :ensure_applied_sla_is_created, if: -> { sla_policy_id_changed? }
  end

  def sla_applicable?
    !contact&.blocked?
  end

  def auto_translate_enabled?
    account.auto_translate_enabled? && !auto_translate_disabled
  end

  # Grava chaves do `additional_attributes` sem apagar as que outro processo gravou desde a leitura (#3759): relê a conversa
  # sob o lock dela e mescla ali, com os callbacks e o webhook de sempre. O bloco recebe a conversa relida e devolve os
  # outros atributos do mesmo save (o `assignee` de quem atende), decididos já com o dado atual. Quem segura o lock da
  # ligação (Call#with_lock) chega aqui na mesma ordem de sempre: ligação, depois conversa.
  # A conversa recém-criada sai do after_create_commit com `display_id` e `uuid` copiados do banco
  # (load_attributes_created_by_db_triggers), marcados como mudança: o valor já é o do banco, e o `lock!` do Rails 8
  # recusa registro com mudança pendente (a ligação que abre conversa nova parava aqui).
  def mesclar_atributos!(atributos)
    clear_attribute_changes(%w[display_id uuid])
    with_lock do
      outros = block_given? ? yield(self).to_h : {}
      update!(additional_attributes: additional_attributes.to_h.merge(atributos), **outros)
    end
  end

  private

  def validate_sla_policy
    # TODO: remove these validations once we figure out how to deal with these cases
    if sla_policy_id.nil? && changes[:sla_policy_id].first.present?
      errors.add(:sla_policy, 'cannot remove sla policy from conversation')
      return
    end

    unless sla_applicable?
      errors.add(:sla_policy, 'cannot be assigned to conversations with blocked contacts')
      return
    end

    if changes[:sla_policy_id].first.present?
      errors.add(:sla_policy, 'conversation already has a different sla')
      return
    end

    errors.add(:sla_policy, 'sla policy account mismatch') if sla_policy&.account_id != account_id
  end

  # handling inside a transaction to ensure applied sla record is also created
  def ensure_applied_sla_is_created
    ActiveRecord::Base.transaction do
      yield
      # Gate central da feature `sla`: mesmo que sla_policy_id seja setado (via conversations#update ou a
      # ação de automação add_sla), NÃO cria o applied_sla quando a conta não tem a feature -> o SLA fica
      # inerte com a flag off (consistente com os controllers e jobs gateados).
      next unless account&.feature_enabled?('sla')

      create_applied_sla(sla_policy_id: sla_policy_id) if applied_sla.blank?
    end
  rescue ActiveRecord::RecordInvalid
    raise ActiveRecord::Rollback
  end
end
