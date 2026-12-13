class Current < ActiveSupport::CurrentAttributes
  attribute :session, :identity, :account, :user, :tool_call_id

  def session=(session)
    super
    self.identity = session&.identity
  end

  def identity=(identity)
    super
    self.user = identity&.users&.active&.find_by(account: account) if account
  end
end
