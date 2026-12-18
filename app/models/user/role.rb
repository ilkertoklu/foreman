module User::Role
  extend ActiveSupport::Concern

  ROLES = { "owner" => "Owner", "member" => "Member", "guest" => "Guest" }.freeze

  included do
    enum :role, ROLES.keys.index_by(&:itself), default: :member
  end

  def role_name
    ROLES.fetch(role)
  end

  def manageable_by?(viewer)
    viewer.owner? && viewer.account_id == account_id && (!owner? || account.owners.many?)
  end

  def demote_unless_last_owner
    demoted = account.with_lock { account.owners.many? && member! }
    reconnect_streams if demoted
    demoted
  end

  def become_member
    transaction do
      member!
      project_accesses.delete_all
    end
    reconnect_streams
  end
end
