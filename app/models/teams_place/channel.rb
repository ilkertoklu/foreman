class TeamsPlace::Channel < ApplicationRecord
  belongs_to :teams_place
  belongs_to :agent

  validates :channel_id, :name, presence: true
  validates :agent, inclusion: { in: ->(channel) { channel.teams_place.shared_agents } }

  scope :alphabetically, -> { order(:name) }

  def self.choose(choice, agent_id:)
    _team_id, channel_id, name = Agent::TeamsChannels.parse(choice)
    create_or_find_by(channel_id: channel_id) { it.assign_attributes(name:, agent_id:) }.tap { it.update(name:, agent_id:) }
  end
end
