module Agent::TeamsAnswering
  extend ActiveSupport::Concern

  included do
    has_one :teams_place, dependent: :nullify
    has_many :teams_channels, class_name: "TeamsPlace::Channel", dependent: :delete_all

    after_update :stop_answering_in_teams, if: -> { saved_change_to_project_id? && project_id.nil? }
  end

  def answers_in_teams?
    teams_place.present?
  end

  def can_answer_in_teams?
    project_id.present? && account.teams_place.present?
  end

  def answer_in_teams
    if project.nil?
      errors.add :project, "must be chosen. Only an agent in a project can answer in Teams"
      false
    elsif (place = account.teams_place)
      place.answer_with(self).tap { reload_teams_place }
    else
      errors.add :base, "Teams hasn’t been added to this account yet."
      false
    end
  end

  def save_answering_in_teams
    transaction do
      (save && answer_in_teams) || raise(ActiveRecord::Rollback)
    end
  end

  def stop_answering_in_teams
    teams_place&.update!(agent: nil)
    teams_channels.delete_all
  end
end
