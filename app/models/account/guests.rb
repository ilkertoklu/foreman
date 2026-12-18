module Account::Guests
  extend ActiveSupport::Concern

  included do
    has_many :guests, -> { active.guest }, class_name: "User"
  end

  def invite_guests(identities, to:, by:)
    identities.partition do |identity|
      invite_guest(identity, to: to)&.tap { AccountMailer.guest_invitation(it, to, by).deliver_later }
    end
  end

  def guest?(identity)
    users.guest.exists?(identity: identity)
  end

  private
    def invite_guest(identity, to:)
      transaction do
        user = users.find_or_initialize_by(identity: identity)

        if user.new_record? || user.deactivated? || user.guest?
          Agent.with_approver(user).find_each { it.remove_approver(user) } unless user.new_record? || user.guest?
          user.update!(role: :guest, deactivated_at: nil, name: user.name.presence || identity.last_used_name || name_from(identity.email_address))
          to.let_in(user)
          user
        end
      end
    end

    def name_from(email_address)
      email_address.split("@").first.tr("._-", " ").split.map(&:capitalize).join(" ")
    end
end
