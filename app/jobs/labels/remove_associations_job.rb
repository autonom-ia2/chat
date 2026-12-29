class Labels::RemoveAssociationsJob < ApplicationJob
  queue_as :default

  def perform(label_title:, account_id:, label_deleted_at:, label_id: nil)
    Labels::DestroyService.new(
      label_title: label_title,
      account_id: account_id,
      label_deleted_at: label_deleted_at,
      label_id: label_id
    ).perform
  end
end
