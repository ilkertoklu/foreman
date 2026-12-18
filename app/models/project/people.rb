module Project::People
  extend ActiveSupport::Concern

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

  def seat(people)
    choosable = people_to_choose_from
    chosen = choosable.where(id: people)
    on_it = choosable.where(id: accesses.select(:user_id)).or(choosable.where(id: guests.select(:id)))
    leaving, arriving = on_it.where.not(id: chosen.select(:id)).includes(:identity).to_a, chosen.where.not(id: on_it.select(:id)).to_a

    transaction do
      take_off leaving
      put_on arriving
    end
    accesses.reset
    members.reset
    guests.reset
    leaving.each(&:reconnect_streams)
  end

  private
    def on_it?(person)
      person.guest? ? guests.include?(person) : accesses.any? { it.user_id == person.id }
    end

    def take_off(people)
      leaving_guests, leaving_members = people.partition(&:guest?)
      accesses.where(user: leaving_members).delete_all
      guests.delete(*leaving_guests)
    end

    def put_on(people)
      people.each { it.guest? ? guests << it : accesses.create!(user: it) }
    end
end
