class Chat::ToolActivity
  SEARCHES = %w[ search find list query lookup browse ].freeze
  QUERIES = %w[ query sql ].freeze
  READS = %w[ get read fetch open view retrieve download show ].freeze

  LIST_ITEM = /^[ \t]*(?:\d+[.)]|[-*•])[ \t]+\S/
  NOTHING_FOUND = /no results?\b|not found|nothing found/i

  class Line
    attr_reader :name, :searched, :queried, :read, :ran, :seconds, :failed, :calls

    def initialize(name)
      @name = name
      @searched = @queried = @came_back_empty = @read = @ran = @seconds = @failed = 0
      @busy = Set.new
      @calls = []
      @runs_ended = {}
    end

    def record(kind, tool_call, running:, withheld: false)
      result = tool_call.result
      @calls << tool_call
      @kind = kind
      @withheld = true if withheld

      if result.nil?
        @busy << kind if running
      elsif kind == :run
        record_run(tool_call)
      elsif result.tool_error_message
        @failed += 1
      elsif kind == :read
        @read += 1
      else
        @searched += 1 if kind == :search
        @queried += 1 if kind == :query
        @came_back_empty += 1 if Chat::ToolActivity.nothing_found?(result.content)
      end
    end

    def record_web_search(search)
      @searched += search.searches
      @came_back_empty += search.searches if search.pages_found.zero?
    end

    def searching? = @busy.include?(:search)
    def querying? = @busy.include?(:query)
    def reading? = @busy.include?(:read)
    def running? = @busy.include?(:run)
    def runs? = @kind == :run
    def busy? = @busy.any?
    def looked_up = searched + queried
    def nothing_found? = looked_up.positive? && @came_back_empty == looked_up
    def all_failed? = failed.positive? && failed == calls.size
    def searched? = looked_up > 0 || searching? || querying?
    def withheld? = @withheld == true

    private
      def record_run(tool_call)
        report = tool_call.result.code_report
        started = [ tool_call.created_at, @runs_ended[tool_call.message_id] ].compact.max
        @runs_ended[tool_call.message_id] = tool_call.result.created_at

        if tool_call.result.tool_error_message || report["error"] || !report.fetch("exit_code", 0).to_i.zero?
          @failed += 1
        else
          @ran += 1
          @seconds += tool_call.result.created_at - started
        end
      end
  end

  def self.nothing_found?(text)
    text = text.to_s
    return true if text.strip.empty?

    if (list = first_list(parse_json(text)))
      list.empty?
    else
      !text.match?(LIST_ITEM) && text.match?(NOTHING_FOUND)
    end
  end

  def self.parse_json(text)
    JSON.parse(text) if text.lstrip.start_with?("{", "[")
  rescue JSON::ParserError
    nil
  end

  def self.first_list(data, depth = 0)
    case data
    when Array then data
    when Hash
      data.values.find { it.is_a?(Array) } ||
        (data.values.lazy.filter_map { first_list(it, depth + 1) if it.is_a?(Hash) }.first if depth < 2)
    end
  end

  attr_reader :asker, :tool_calls

  def initialize(tool_calls, connections:, chat: nil, decisions: nil, running: false, web_search: nil, reveals: ->(_) { true }, asker: nil)
    @tool_calls, @connections, @chat, @decisions, @running, @web_search, @reveals, @asker = tool_calls, connections, chat, decisions, running, web_search, reveals, asker
  end

  def decision_on(tool_call)
    @decisions ||= Decision.for(@tool_calls, chat: @chat).index_by(&:id)
    @decisions[tool_call.id]
  end

  def lines
    @lines ||= begin
      lines = {}

      @tool_calls.each do |tool_call|
        next if decision_on(tool_call).denied?

        name, kind = classify(tool_call)
        (lines[name] ||= Line.new(name)).record(kind, tool_call, running: @running, withheld: !@reveals.(tool_call)) if kind
      end
      (lines["Web"] ||= Line.new("Web")).record_web_search(@web_search) if @web_search

      lines.values
    end
  end

  def groups
    @groups ||= begin
      lines_by_name = lines.index_by(&:name)
      grouped = @tool_calls.reject { shown_as_its_own_card?(it) }.group_by { group_name_of(it) }
        .map { |name, calls| Group.new(name, line: lines_by_name[name], calls: calls, running: running?) }

      grouped + (lines_by_name.keys - grouped.map(&:name)).map { Group.new(it, line: lines_by_name[it], calls: [], running: running?) }
    end
  end

  def shown_as_its_own_card?(tool_call)
    decision = decision_on(tool_call)
    decision.awaiting? || ((decision.signed? || decision.rehearsed?) && reveals?(tool_call))
  end

  def any?
    lines.any?
  end

  def running?
    @running
  end

  def searched_count
    lines.count(&:searched?)
  end

  def read_count
    lines.sum(&:read)
  end

  def only_asked?
    groups.any? && groups.all? { |group| group.line.nil? && group.calls.map { decision_on(it) }.all?(&:asked_person?) }
  end

  def only_connected?
    groups.one? && groups.sole.line.nil? && groups.sole.calls.map { decision_on(it) }.all? { it.asked_to_connect? && it.server_question_answered? }
  end

  def ran_code?
    lines.any? { it.ran > 0 }
  end

  def reveals?(tool_call)
    @reveals.(tool_call)
  end

  def revealed_tool_call_ids
    @tool_calls.select { reveals?(it) }.map(&:tool_call_id)
  end

  def title_of(tool_call)
    connection_of(tool_call.name)&.tool_title(tool_call.name)
  end

  private
    def group_name_of(tool_call)
      Chat::BuiltInTool.named(tool_call.name)&.group || connection_of(tool_call.name)&.display_name || Chat::Approvals.tool_label(tool_call.name, source: nil)
    end

    def classify(tool_call)
      tool_name = tool_call.name

      if (source = Chat::BuiltInTool.named(tool_name)&.source)
        [ source, tool_name == RubyLLM::CodeExecution.tool_name ? :run : kind_of(tool_name) ]
      elsif (connection = connection_of(tool_name))
        [ connection.display_name, kind_of(connection.server_tool_name(tool_name)) || (:read if ran_as_a_read?(tool_call)) ]
      end
    end

    def ran_as_a_read?(tool_call)
      decision = decision_on(tool_call)
      tool_call.approval.nil? && !decision.changed_without_asking? && !decision.rehearsed?
    end

    def connection_of(tool_name)
      @connections.detect { it.owns_tool?(tool_name) }
    end

    def kind_of(name)
      name.underscore.split(/[^a-z]+/).each do |word|
        return :query if QUERIES.include?(word)
        return :search if SEARCHES.include?(word)
        return :read if READS.include?(word)
      end
      nil
    end
end
