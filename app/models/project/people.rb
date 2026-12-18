module Project::People
  extend ActiveSupport::Concern

  included do
    attribute :person_ids
    normalizes :person_ids, with: -> { it.compact_blank.map(&:to_i) }

    after_save -> { seat person_ids }, if: :saved_change_to_person_ids?
  end

  def people
    insiders = account.members.alphabetically
    insiders = insiders.where(id: creator_id).or(insiders.owner).or(insiders.where(id: accesses.select(:user_id))) if invite_only?
    insiders.to_a + guests.to_a
  end

  def people_always_on
    [ creator, *account.users.active.owner.alphabetically.where.not(id: creator_id) ].compact
  end

  def people_to_choose_from
    hq? ? User.none : account.users.active.not_owner.alphabetically.where.not(id: creator_id)
  end

  def seated?(person)
    return true if person.id == creator_id
    !person.deactivated? && person.account_id == account_id && (person.owner? || on_it?(person))
  end

  def chosen?(person)
    person_ids ? person_ids.include?(person.id) : seated?(person)
  end

  def seat(people)
    choosable = people_to_choose_from
    chosen = choosable.where(id: people)
    on_it = choosable.where(id: accesses.select(:user_id))
    leaving, arriving = on_it.where.not(id: chosen.select(:id)).includes(:identity).to_a, chosen.where.not(id: on_it.select(:id)).to_a

    transaction do |transaction|
      accesses.revoke_from leaving
      accesses.grant_to arriving
      transaction.after_commit { leaving.each(&:reconnect_streams) }
    end
    accesses.reset
    members.reset
    guests.reset
  end

  private
    def on_it?(person)
      accesses.any? { it.user_id == person.id }
    end
end
