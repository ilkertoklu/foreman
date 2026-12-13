class Integration::Microsoft < Integration
  class Error < RubyLLM::MCP::Error; end

  def self.http(url)
    Upstream.http(url, timeout: CALL_TIMEOUT)
  end

  def serve(mcp, connection)
    mcp.transport EmptyServer.new
    tools.each { mcp.tool it }
  end

  def authorization_for(connection)
    Authorization.new(connection, **client_credentials)
  end

  def check(connection)
    Graph.new(connection.authorization).get("me", "$select" => "id")
  end

  def signed_in_as(connection)
    Graph.new(connection.authorization).get("me", "$select" => "mail,userPrincipalName").values_at("mail", "userPrincipalName").compact_blank.first
  end

  def tool_title(name, **)
    tools.find { it.tool_name == name }&.title || super
  end

  private
    def tools
      [ SearchMail, ReadMail, ReadMailAttachment, CreateDraft, CreateReplyDraft, SendDraft,
        ListEvents, CreateEvent, ReadMeetingTranscript,
        SearchFiles, ReadFile,
        ListTeamsChats, ReadTeamsChat, SendTeamsChatMessage, ListTeamsChannels, ReadTeamsChannel, PostTeamsChannelMessage ]
    end
end
