module Account::JoinCode
  extend ActiveSupport::Concern

  included do
    has_secure_token :join_code
  end

  def invite(identities, by:)
    identities.each { AccountMailer.invitation(self, it, by).deliver_later }
  end

  def join(identity, name:)
    raise ActiveRecord::RecordNotFound if guest?(identity)

    users.create_or_find_by!(identity: identity) { it.name = name }.tap do |user|
      user.update!(name: name, deactivated_at: nil) if user.deactivated?
    end
  end
end
