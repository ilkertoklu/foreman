class Integration::Microsoft::PostTeamsChannelMessage < Integration::Microsoft::Tool
  include Teams

  def self.title = "Post to Teams channel"

  description "Writes a post in a Teams channel, or a reply to a post. Everyone in the channel sees it right away. Write the " \
    "channel's name exactly as list_teams_channels gives it: the person sees it when approving, and nothing is posted if it doesn't match."
  parameter :team_id, description: "Team id"
  parameter :channel_id, description: "Channel id"
  parameter :channel_name, description: "The channel's name as list_teams_channels gives it"
  parameter :message, description: "The message as plain text"
  parameter :reply_to, description: "Id of the post to reply to; starts a new post if empty", required: false

  def execute(team_id:, channel_id:, channel_name:, message:, reply_to: nil)
    channel_path = "teams/#{escape(team_id)}/channels/#{escape(channel_id)}"
    ensure_named graph.get(channel_path, "$select" => "displayName")["displayName"], channel_name, "This channel's"

    path = reply_to.present? ? "#{channel_path}/messages/#{escape(reply_to)}/replies" : "#{channel_path}/messages"
    post = graph.post(path, body: { contentType: "text", content: message })
    "#{reply_to.present? ? "Reply" : "Post"} written in the Teams channel — #{post["webUrl"]}"
  end
end
