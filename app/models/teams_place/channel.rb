class TeamsPlace::Channel < ApplicationRecord
  belongs_to :teams_place
  belongs_to :agent

  validates :channel_id, :name, presence: true
  validates :agent, inclusion: { in: ->(channel) { channel.teams_place.shared_agents } }

  scope :alphabetically, -> { order(:name) }

  def self.choose(choice)
    _team_id, channel_id, name = Agent::TeamsChannels.parse(choice)
    find_or_initialize_by(channel_id: channel_id).tap { it.name = name }
  end
end
