class Agent::TeamsChannels
  def self.choice(team_id, channel_id, name)
    [ team_id, channel_id, name ].join("|")
  end

  def self.parse(choice)
    choice.to_s.split("|", 3).map(&:presence)
  end

  def initialize(user)
    @connection = user.connection_to("microsoft")
  end

  def to_a
    return [] unless @connection

    Integration::Microsoft::Graph.new(@connection.authorization).joined_teams.flat_map do |team|
      team["channels"].map do |channel|
        name = "#{team["displayName"]} › #{channel["displayName"]}"
        [ name, self.class.choice(team["id"], channel["id"], name) ]
      end
    end
  rescue Integration::Microsoft::Error
    []
  end
end
