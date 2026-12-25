# One batch at a time between the job that strips a deleted label and the Guide's undo that puts it back (#4085): each one
# sees what the other finished, never half of it.
module Labels::Trava
  # First key of pg_advisory_xact_lock(int, int); the second is the account.
  CHAVE = 4085

  module_function

  def com(account)
    ActiveRecord::Base.transaction do
      ActiveRecord::Base.connection.execute("SELECT pg_advisory_xact_lock(#{CHAVE}, #{account.id.to_i})")
      yield
    end
  end
end
