class Integration::Microsoft::ListTeamsChannels < Integration::Microsoft::Tool
  def self.title = "List Teams channels"

  description "Lists the Teams teams the person belongs to, with their channels."

  def read_only? = true

  def execute
    teams = graph.joined_teams
    return "The person isn't a member of any Teams team." if teams.empty?

    teams.map do |team|
      "## #{team["displayName"]}\nteam: #{team["id"]}\n" + team["channels"].map { "- #{it["displayName"]} — #{it["webUrl"]}\n  channel: #{it["id"]}" }.join("\n")
    end.join("\n\n")
  end
end
