class Integration::Microsoft::ReadTeamsChannel < Integration::Microsoft::Tool
  include Teams

  def self.title = "Read Teams channel"

  description "Reads the latest posts in a Teams channel, with their replies."
  parameter :team_id, description: "Team id from list_teams_channels"
  parameter :channel_id, description: "Channel id from list_teams_channels"

  def read_only? = true

  def execute(team_id:, channel_id:)
    posts = graph.channel_posts(team_id, channel_id, replies: true)
    return "There are no posts in this channel." if posts.empty?

    posts.reverse.map do |post|
      replies = conversation(post["replies"].to_a.sort_by { it["createdDateTime"].to_s }).map { "    ↳ #{it}" }
      [ "#{conversation([ post ]).first}\n  post: #{post["id"]} — #{post["webUrl"]}", *replies ].join("\n")
    end.join("\n\n")
  end
end
