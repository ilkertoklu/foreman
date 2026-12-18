class Chat::ToolActivity::Turns
  OPEN_TOOLS = [ Chat::ProposeAgentTool, Chat::AskPersonTool ].map(&:tool_name).freeze
  UNSOURCED_TOOLS = [ Chat::RememberTool, RubyLLM::CodeExecution ].map(&:tool_name).freeze

  def initialize(chat, viewer: nil)
    @chat, @viewer = chat, viewer
    @guest = viewer&.guest?
    questions = chat.messages.questions.order(:id).pluck(:id, :content)
    @question_ids = questions.map(&:first)
    @question_texts = questions.to_h { |id, content| [ id, content.to_s ] }
    calls = chat.tool_calls.includes(:result).to_a
    @decisions = Decision.for(calls, chat: chat).index_by(&:id)
    @calls_by_turn = calls.group_by { turn_of(it.message_id) }
    @answer_by_turn = chat.messages.answers.with_content.where.not(id: calls.map(&:message_id)).order(:id).ids.index_by { turn_of(it) }
  end

  def working_on(message)
    turn = turn_of(message.id)
    calls = @calls_by_turn.fetch(turn, [])

    if calls.first&.message_id == message.id
      answer = answers_in(turn).find { it.id == answer_in(turn) }
      activity calls, running: @chat.responding? && turn == (@question_ids.last || 0), web_search: answer&.web_search
    end
  end

  def answered?(message)
    answer_in(turn_of(message.id)).present?
  end

  def answered_by(message)
    turn = turn_of(message.id)

    if answer_in(turn) == message.id && @calls_by_turn.fetch(turn, []).none? && (web_search = message.web_search)
      activity [], web_search: web_search
    end
  end

  def decision_on(tool_call)
    @decisions.fetch(tool_call.id) { Decision.new(tool_call, chat: @chat) }
  end

  def reveals?(tool_call)
    return false if @guest

    OPEN_TOOLS.include?(tool_call.name) || public_page?(tool_call) || reads_only_files?(tool_call) || asker_viewing?
  end

  def reveals_file?(attachment)
    return false if @guest

    if (call = @calls_by_turn.values.flatten.find { it.tool_call_id == Chat.made_by(attachment) })
      reveals?(call) || answered_with?(call)
    else
      @viewer == @chat.creator
    end
  end

  def withholds?(message)
    withheld_in?(turn_of(message.id))
  end

  def withholds_sources?(message)
    withheld_in?(turn_of(message.id), sources: true)
  end

  def withholds_links?(message)
    withheld_in?(turn_of(message.id), links: true)
  end

  def withholds_any?
    @calls_by_turn.keys.any? { withheld_in?(it) }
  end

  def disclosure(message)
    return Message::Disclosure.nothing if @guest

    turn = turn_of(message.id)
    (@disclosures ||= {})[turn] ||= if withheld_in?(turn, links: true)
      Message::Disclosure.new(allowed: open_urls(turn), note: "(only #{@chat.creator.name} sees the link)")
    else
      Message::Disclosure.everything
    end
  end

  def disclosed(message, text = message.content)
    disclosure(message).text(text)
  end

  def sources_of(message)
    return [] if @guest

    turn = turn_of(message.id)
    if withheld_in?(turn, sources: true)
      revealed = revealed_calls(turn).map(&:tool_call_id)
      message.sources.select { it.web? || revealed.include?(it.from) }
    else
      kept = @calls_by_turn.fetch(turn, []).reject { reveals?(it) }.map(&:tool_call_id)
      message.sources.reject { kept.include?(it.from) }
    end
  end

  private
    def activity(calls, **options)
      @connections ||= @chat.creator.available_connections.to_a
      Chat::ToolActivity.new(calls, connections: @connections, chat: @chat, decisions: @decisions, reveals: method(:reveals?), asker: @chat.creator, **options)
    end

    def asker_viewing?
      @viewer.present? && @viewer.id == @chat.creator_id
    end

    def withheld_in?(turn, sources: false, links: false)
      (@withheld ||= {}).fetch([ turn, sources, links ]) do
        @withheld[[ turn, sources, links ]] = !asker_viewing? && @calls_by_turn.fetch(turn, []).any? { keeps_back?(it, sources: sources, links: links) }
      end
    end

    def keeps_back?(tool_call, sources:, links:)
      if reveals?(tool_call) then false
      elsif sources || links then ran?(tool_call) && !(sources && UNSOURCED_TOOLS.include?(tool_call.name))
      else true
      end
    end

    def ran?(tool_call)
      !decision_on(tool_call).denied?
    end

    def answered_with?(tool_call)
      @chat.messages.answers.with_content.where(id: tool_call.message_id..).any? { it.source_call_ids.include?(tool_call.tool_call_id) }
    end

    def revealed_calls(turn)
      @calls_by_turn.fetch(turn, []).select { reveals?(it) }
    end

    def open_urls(turn)
      (@open_urls ||= {})[turn] ||= public_urls(turn) + revealed_calls(turn).flat_map { Message.unescaped(it.result&.content).scan(Message::ADDRESS_PATTERN) }
    end

    def reads_only_files?(tool_call)
      path = tool_call.arguments["path"]
      case tool_call.name
      when "list_files" then true
      when "read_file", "search_files" then path.present? && !RubyLLM::FileStore.inside?(RubyLLM::FileStore.path(path), Chat::Files::RESULTS)
      else false
      end
    rescue ArgumentError
      false
    end

    def public_page?(tool_call)
      tool_call.name == Chat::WebPageTool.tool_name && public_urls(turn_of(tool_call.message_id)).include?(tool_call.arguments.to_h["url"])
    end

    def public_urls(turn)
      (@public_urls ||= {})[turn] ||= @question_texts[turn].to_s.scan(Message::ADDRESS_PATTERN).to_set + web_urls(turn)
    end

    def web_urls(turn)
      answers_in(turn).flat_map { Array(it.citations).map(&:url) }.to_set
    end

    def answers_in(turn)
      @answers ||= @chat.messages.answers.select(:id, :sources, :citations).order(:id).group_by { turn_of(it.id) }
      @answers.fetch(turn, [])
    end

    def turn_of(message_id)
      index = @question_ids.bsearch_index { it >= message_id } || @question_ids.size
      index.zero? ? 0 : @question_ids[index - 1]
    end

    def answer_in(turn)
      @answer_by_turn[turn]
    end
end
