module AutoAssignmentHandler
  extend ActiveSupport::Concern
  include Events::Types

  included do
    before_save :run_legacy_auto_assignment, unless: :new_record?
    # Fork (#3326): a conversation created by a history import never triggers assignment.
    after_save :run_auto_assignment, unless: -> { saved_change_to_id? && nasceu_da_trazida? }
  end

  # A conversa já aberta que saiu do nome do robô (#4265): vai para alguém da equipe, se a caixa distribui sozinha.
  def distribuir_a_equipe
    return unless should_run_auto_assignment?
    return ::AutoAssignment::AssignmentJob.enqueue_for_inbox(inbox_id) if inbox.auto_assignment_v2_enabled?

    ::AutoAssignment::AgentAssignmentService.new(conversation: self, allowed_agent_ids: legacy_allowed_agent_ids).perform
  end

  private

  # Legacy (V1) assignment for status changes runs inside the same save, so status and
  # assignee commit as one change-set; a follow-up save would reset saved_changes and
  # hide the status change from the after_commit callbacks (no conversation.opened).
  def run_legacy_auto_assignment
    return unless status_changed? && open?
    return if inbox.auto_assignment_v2_enabled?
    return unless should_run_auto_assignment?

    AutoAssignment::AgentAssignmentService.new(conversation: self, allowed_agent_ids: legacy_allowed_agent_ids).assign_under_lock
  end

  def run_auto_assignment
    # Assignment V2: Also trigger assignment when conversation is resolved or snoozed,
    # bypassing the open-only condition so the AssignmentJob can redistribute capacity.
    return unless conversation_status_changed_to_open? || conversation_status_changed_to_resolved_or_snoozed?
    return unless should_run_auto_assignment?

    if inbox.auto_assignment_v2_enabled?
      # Enqueue after commit so the job's scan can see this conversation.
      # Fork (upgrade 4.19.1, #3119): only this part of the handler comes from upstream (#16154, class A).
      # The skip for an assignee set in the same save (inventory #24) stays refused.
      inbox_id = inbox.id
      ActiveRecord.after_all_transactions_commit do
        AutoAssignment::AssignmentJob.enqueue_for_inbox(inbox_id)
      end
    elsif saved_change_to_id?
      # Legacy (V1) assignment for new conversations stays post-save: their status is only
      # finalized by before_create callbacks, which run after before_save.
      AutoAssignment::AgentAssignmentService.new(conversation: self, allowed_agent_ids: legacy_allowed_agent_ids).perform
    end
  end

  def legacy_allowed_agent_ids
    # If conversation has a team, only consider team members for assignment
    team_id.present? ? team_member_ids_with_capacity : inbox.member_ids_with_assignment_capacity
  end

  def conversation_status_changed_to_resolved_or_snoozed?
    inbox.auto_assignment_v2_enabled? && saved_change_to_status? && (resolved? || snoozed?)
  end

  def team_member_ids_with_capacity
    return [] if team.blank? || team.allow_auto_assign.blank?

    inbox.member_ids_with_assignment_capacity & team.members.ids
  end

  def should_run_auto_assignment?
    return false unless inbox.enable_auto_assignment?
    # #3670: a conversa do conector do WhatsApp (Waha::IntegracaoDoConector) não é de cliente e não vai para ninguém.
    return false if Waha::IntegracaoDoConector.da_integracao?(self)
    # Assignment V2: Resolved/snoozed conversations still have an assignee, so bypass the
    # assignee-blank check below. The AssignmentJob needs to run to rebalance assignments.
    return true if conversation_status_changed_to_resolved_or_snoozed?
    return false if assignee_agent_bot_id.present?

    # run only if assignee is blank or doesn't have access to inbox
    assignee.blank? || inbox.members.exclude?(assignee)
  end
end
