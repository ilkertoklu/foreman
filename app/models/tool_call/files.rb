module ToolCall::Files
  def reads_only_files?
    path = arguments["path"]
    case name
    when "list_files" then true
    when "read_file", "search_files" then path.present? && !RubyLLM::FileStore.inside?(RubyLLM::FileStore.path(path), Chat::Files::RESULTS)
    else false
    end
  rescue ArgumentError
    false
  end
end
