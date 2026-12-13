module ToolTitle
  WORDS = {
    "id" => "ID", "url" => "URL", "api" => "API", "mcp" => "MCP", "sha" => "SHA", "jql" => "JQL", "cql" => "CQL", "crm" => "CRM",
    "github" => "GitHub", "gitlab" => "GitLab", "hubspot" => "HubSpot", "jira" => "Jira", "confluence" => "Confluence",
    "atlassian" => "Atlassian", "gmail" => "Gmail", "google" => "Google", "outlook" => "Outlook", "copilot" => "Copilot", "duo" => "Duo"
  }.freeze

  class << self
    def readable(name)
      sentence words(name)
    end

    def action(word)
      word.capitalize if word.match?(/\A[a-z]+\z/)
    end

    def field(name)
      words = words(name)
      sentence words unless words.any? { it.match?(/\d/) }
    end

    private
      def words(name)
        name.to_s.underscore.split(/[^a-z0-9]+/).compact_blank.map { WORDS.fetch(it, it) }
      end

      def sentence(words)
        words.join(" ").sub(/\A[a-z]/, &:upcase).presence
      end
  end
end
