class Chat::BuiltInTool
  attr_reader :name, :label, :source, :group

  def self.named(name)
    ALL[name]
  end

  def self.names
    ALL.keys
  end

  def initialize(name, label:, source: nil, group: source || label)
    @name, @label, @source, @group = name, label, source, group
  end

  ALL = [
    new(Chat::WebPageTool.tool_name, label: "Read a web page", source: "Web"),
    new(Chat::SearchChatsTool.tool_name, label: "Searched your chats", source: "Chats"),
    new(Chat::ReadChatTool.tool_name, label: "Read a chat", source: "Chats"),
    new(RubyLLM::CodeExecution.tool_name, label: "Run code", source: "Code"),
    new(RubyLLM::FileStore::Tools::List.tool_name, label: "List the chat’s files", source: "Files"),
    new(RubyLLM::FileStore::Tools::Read.tool_name, label: "Read a chat file", source: "Files"),
    new(RubyLLM::FileStore::Tools::Search.tool_name, label: "Search the chat’s files", source: "Files"),
    new(Chat::RememberTool.tool_name, label: "Remember", group: "Memory"),
    new(Chat::AskPersonTool.tool_name, label: "Ask a person", group: "Question"),
    new(Chat::ProposeAgentTool.tool_name, label: "Create an agent", group: "Agent proposal"),
    new(Chat::ConnectServiceTool.tool_name, label: "Connect a tool"),
    new(Chat::TeamsAgentTool.tool_name, label: "Choose the agent that answers in Teams")
  ].index_by(&:name).freeze
end
