# frozen_string_literal: true

class Autonomia::UserLink < ApplicationRecord
  self.table_name = 'autonomia_user_links'

  belongs_to :user

  validates :identity_user_id, presence: true, uniqueness: true

  # #3323: { user_id => e-mail do login único }. Com mais de um vínculo, vale o do login mais recente.
  def self.login_emails_for(users)
    where(user_id: users.map(&:id)).order(:updated_at, :id).pluck(:user_id, :email).to_h
  end
end
