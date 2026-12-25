# Com função personalizada, atende quem opera conversas; quem só lê ou cuida de outra área não recebe a tela (#4087).
module Enterprise::Onboarding::PrimeiroDia
  private

  def atende?
    super && (@account_user.custom_role_id.blank? || @account_user.permissions.intersect?(Enterprise::ConversationPolicy::OPERATING_KEYS))
  end
end
