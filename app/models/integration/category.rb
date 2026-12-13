class Integration::Category
  Service = Data.define(:name, :integration) do
    def key
      name.parameterize(separator: "_")
    end

    def description
      SERVICE_DESCRIPTIONS.fetch(name) { integration.description }
    end
  end

  SERVICE_DESCRIPTIONS = {
    "OneDrive" => "Search and read your OneDrive files.",
    "SharePoint" => "Search and read the document libraries on your SharePoint sites.",
    "Outlook" => "Read your Outlook email and calendar, write drafts and send them once you approve.",
    "Teams" => "Read Teams chats, channels and meeting transcripts, and send messages once you approve."
  }.freeze

  SHELVES = {
    "Files" => { "Google Drive" => :google_drive, "OneDrive" => :microsoft, "SharePoint" => :microsoft },
    "Email and calendar" => { "Gmail" => :gmail, "Google Calendar" => :google_calendar, "Outlook" => :microsoft },
    "Chat" => { "Teams" => :microsoft },
    "Projects and docs" => { "GitHub" => :github, "GitLab" => :gitlab, "Jira and Confluence" => :atlassian },
    "CRM" => { "HubSpot" => :hubspot }
  }.freeze

  UNSHELVED = "Other"

  attr_reader :name, :services

  class << self
    def all
      shelved = SHELVES.map { |name, services| new(name, services.map { |service, key| Service.new(service, Integration.find(key)) }) }
      (shelved + [ new(UNSHELVED, unshelved_services) ]).select { it.services.any? }
    end

    private
      def unshelved_services
        shelved_keys = SHELVES.values.flat_map(&:values).map(&:to_s)
        Integration.all.reject { it.custom? || it.key.in?(shelved_keys) }.map { Service.new(it.name, it) }
      end
  end

  def initialize(name, services)
    @name, @services = name, services
  end

  def key
    name.parameterize(separator: "_")
  end
end
