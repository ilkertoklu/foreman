class Integration
  GOOGLE_SCOPE = "https://www.googleapis.com/auth/"
  CALL_TIMEOUT = 60.seconds

  attr_reader :key, :name, :description, :url, :oauth, :services, :provider, :consent, :profile

  class << self
    def all
      catalog.values
    end

    def connectable
      all.select { it.available? && !it.custom? }
    end

    def ready
      all.reject(&:custom?)
    end

    def find(key)
      catalog.fetch(key.to_s) { raise ActiveRecord::RecordNotFound }
    end

    def keys
      catalog.keys
    end

    def register(key, type: self, **options)
      catalog[key.to_s] = type.new(key: key.to_s, **options)
    end

    def server_title(definition)
      [ definition["title"], definition.dig("annotations", "title") ].find { it.is_a?(String) && it.present? }&.strip
    end

    private
      def catalog
        @catalog ||= {}
      end
  end

  def initialize(key:, name:, description:, url: nil, oauth: {}, token: false, services: nil, provider: nil, consent: [], profile: nil, irrevocable: [])
    @key, @name, @description, @url, @oauth, @token = key, name, description, url, oauth, token
    @services = services || [ name ]
    @provider = provider || name
    @consent = consent
    @profile = profile
    @irrevocable = irrevocable
  end

  def custom?
    key == "custom"
  end

  def available?
    oauth_ready? || token?
  end

  def needs_form?
    custom? || (token? && !oauth_ready?)
  end

  def oauth_ready?
    oauth.is_a?(Hash) && (oauth[:client].nil? || client_credentials.values.all?(&:present?))
  end

  def token?
    @token
  end

  def grants_permissions_one_by_one?
    oauth.is_a?(Hash) && oauth[:client] == :google
  end

  def mcp_for(connection, chat: nil)
    server = Class.new(ConnectionServer)
    server.default_name = connection.tool_prefix
    server.prefix connection.tool_prefix
    serve(server, connection)
    server.new(connection: connection, chat: chat, context: connection.mcp_context)
  end

  def serve(mcp, connection)
    mcp.url connection.server_url

    if connection.access_token.present?
      mcp.bearer_token { connection.access_token }
    elsif oauth_ready?
      mcp.oauth owner: :connection, scopes: oauth[:scopes], **client_credentials
    end
  end

  def authorization_for(connection)
    connection.mcp
  end

  def check(connection)
    connection.mcp.tools
  end

  def signed_in_as(connection)
    return unless profile

    url, *name = profile
    response = Upstream.http(url, timeout: CALL_TIMEOUT).get(url, nil, connection.mcp.authorization_headers("GET"))
    JSON.parse(response.body).dig(*name).presence if response.success?
  end

  def tool_title(name, server_title: nil)
    server_title.presence || ToolTitle.readable(name) || name
  end

  def always_asks?(name)
    name.in?(@irrevocable)
  end

  def client_credentials
    if client = oauth.is_a?(Hash) && oauth[:client]
      { client_id: credential(:"#{client}_client_id"), client_secret: credential(:"#{client}_client_secret") }
    else
      {}
    end
  end

  private
    def credential(name)
      ENV[name.to_s.upcase].presence || Rails.application.credentials.dig(name)
    end

  register :microsoft, type: Integration::Microsoft, name: "Microsoft 365", oauth: { client: :microsoft }, services: %w[ Outlook OneDrive SharePoint Teams ],
    irrevocable: %w[ send_draft ],
    provider: "Microsoft", consent: [ "See your profile", "Read your email, write drafts and send them", "See and edit your calendar",
                                      "Read your OneDrive and SharePoint files", "See your teams and channels",
                                      "Read your Teams chats and write in chats and channels", "See your meetings",
                                      "Keep this access while you’re away from the app" ],
    description: "Outlook email and calendar, OneDrive and SharePoint files, and Teams chats, channels and meeting transcripts."
  register :github, name: "GitHub", description: "Repositories, issues and pull requests.",
    url: "https://api.githubcopilot.com/mcp/", oauth: { client: :github }, token: true, profile: [ "https://api.github.com/user", "login" ]
  register :gmail, type: Integration::Gmail, name: "Gmail", description: "Search and read your email, write drafts and send them once you approve. Attachments can’t be read here; to share an attached file, forward the email to an agent’s address.",
    url: "https://gmailmcp.googleapis.com/mcp/v1", provider: "Google", profile: [ "https://gmail.googleapis.com/gmail/v1/users/me/profile", "emailAddress" ],
    consent: [ "See your email and settings", "Write and manage drafts", "Send email on your behalf" ],
    oauth: { client: :google, scopes: %W[ #{GOOGLE_SCOPE}gmail.readonly #{GOOGLE_SCOPE}gmail.compose #{GOOGLE_SCOPE}gmail.send ] }, irrevocable: %w[ send_draft ]
  register :google_drive, name: "Google Drive", description: "Search your files and read what’s in them.",
    url: "https://drivemcp.googleapis.com/mcp/v1", provider: "Google", profile: [ "https://www.googleapis.com/drive/v3/about?fields=user", "user", "emailAddress" ],
    consent: [ "See and download your Drive files", "Edit the files you open or create with Foreman" ],
    oauth: { client: :google, scopes: %W[ #{GOOGLE_SCOPE}drive.readonly #{GOOGLE_SCOPE}drive.file ] }
  register :google_calendar, name: "Google Calendar", description: "See your meetings and when you’re free.",
    url: "https://calendarmcp.googleapis.com/mcp/v1", provider: "Google", consent: [ "See your calendars" ],
    profile: [ "https://www.googleapis.com/calendar/v3/calendars/primary", "id" ],
    oauth: { client: :google, scopes: %W[ #{GOOGLE_SCOPE}calendar.readonly ] }
  register :gitlab, name: "GitLab", description: "Issues, merge requests and Duo Agent Platform sessions.",
    url: "https://gitlab.com/api/v4/mcp", oauth: {}, token: true, profile: [ "https://gitlab.com/api/v4/user", "username" ]
  register :hubspot, name: "HubSpot", description: "Contacts, companies, deals, tickets and campaigns.",
    url: "https://mcp.hubspot.com/", oauth: { client: :hubspot },
    consent: [ "See and edit your CRM records and activities", "See the conversations in your inbox",
               "See your campaigns and marketing stats" ]
  register :atlassian, name: "Jira and Confluence", description: "Jira issues and Confluence pages.", url: "https://mcp.atlassian.com/v1/mcp",
    services: %w[ Jira Confluence ], provider: "Atlassian"
  register :custom, name: "Custom MCP server", description: "Connect any tool that supports MCP with its address and an access token.",
    oauth: false, token: true
end
