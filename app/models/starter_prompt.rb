StarterPrompt = Data.define(:label, :question) do
  def gloss
    question.end_with?(": ") ? "#{question}…" : question
  end
end

class StarterPrompt
  LIMIT = 4

  EVERYDAY = [
    new("Read a page", "Read this page and tell me what matters: "),
    new("Summarize a file", "Summarize the file I attached, then list what I need to do.")
  ].freeze

  ACROSS_TOOLS = {
    %w[ gmail google_drive ] => [ "Contract renewals", "Which contracts renew this month? Look at the emails in Gmail and the files in Drive." ],
    %w[ gmail google_calendar ] => [ "Ready for tomorrow", "Write a short prep note for my meetings tomorrow: who’s coming, and what did we talk about in our latest emails?" ]
  }.freeze

  BY_INTEGRATION = {
    "microsoft" => [
      [ "Contract renewals", "Which contracts renew this month? Look at the emails in Outlook and the files in OneDrive." ],
      [ "Asked of me in Teams", "List the questions people asked me in Teams this week that I haven’t answered yet." ],
      [ "Ready for tomorrow", "Write a short prep note for my meetings tomorrow: who’s coming, and what did we talk about in our latest emails?" ]
    ],
    "gmail" => [
      [ "Waiting for a reply", "List my important emails that are waiting for a reply, oldest first." ],
      [ "What we promised customers", "What did we promise customers by email in the last month? Include the dates we gave." ],
      [ "Invoices", "List the invoice and payment emails that came in this month, with the amounts written in them." ]
    ],
    "google_drive" => [
      [ "Price changes", "What changed most recently in our price list? Compare the newest price list in Drive with the one before it." ],
      [ "Latest report", "Find the latest report in Drive and summarize it in three points." ],
      [ "Contract renewals", "Find the contracts in Drive that renew this month or next." ]
    ],
    "google_calendar" => [
      [ "My week", "Summarize my meetings this week, and point out the ones that overlap or need preparation." ],
      [ "My free time", "Where can I find two uninterrupted hours to work this week?" ],
      [ "Meeting load", "How many hours did I spend in meetings last month? Who did I meet with most?" ]
    ],
    "github" => [
      [ "What’s holding up the release", "What’s holding up the next release? Show the open pull requests and the critical issues." ],
      [ "Waiting for my review", "List the pull requests waiting for my review, oldest first." ],
      [ "Merged this week", "Summarize the pull requests merged this week in a short note for the team." ]
    ],
    "gitlab" => [
      [ "What’s holding up the release", "What’s holding up the next release? Show the open merge requests and the critical issues." ],
      [ "Waiting for my review", "List the merge requests waiting for my review, oldest first." ],
      [ "Merged this week", "Summarize the merge requests merged this week in a short note for the team." ]
    ],
    "hubspot" => [
      [ "Stalled deals", "List the open deals in HubSpot with no activity for two weeks, with their owner and amount." ],
      [ "Closing this month", "Group the HubSpot deals expected to close this month by stage, and point out the ones that look at risk." ],
      [ "Customer history", "Summarize a customer’s latest calls, emails and open support tickets in HubSpot: " ]
    ],
    "atlassian" => [
      [ "Assigned to me", "List the open Jira issues assigned to me, by priority." ],
      [ "What’s holding up the release", "What’s holding up the next release? Show the open blockers in Jira." ],
      [ "Decisions made", "Summarize the decisions written in Confluence this month, with links to their pages." ]
    ]
  }.freeze

  class << self
    def for(user)
      connections = user.available_connections.sort_by.with_index { |connection, position| [ Integration.keys.index(connection.integration_key), position ] }
      keys = connections.map(&:integration_key)

      prompts = ACROSS_TOOLS.select { |tools, _| (tools - keys).empty? }.values.map { new(*it) }
      queues = connections.map { |connection| (BY_INTEGRATION[connection.integration_key] || about(connection)).map { new(*it) } }

      while prompts.size < LIMIT && queues.any?(&:any?)
        queues.each do |queue|
          queue.shift while queue.any? && prompts.any? { it.label == queue.first.label }
          prompts << queue.shift if queue.any? && prompts.size < LIMIT
        end
      end

      prompts.first(LIMIT)
    end

    private
      def about(connection)
        [
          [ "What changed this week", "What changed in #{connection.display_name} this week? Summarize what matters." ],
          [ "Waiting on me", "What in #{connection.display_name} is waiting for my reply or approval?" ]
        ]
      end
  end
end
