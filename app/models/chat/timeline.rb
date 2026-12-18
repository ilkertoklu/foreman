class Chat::Timeline
  Decision = Data.define(:label, :state, :decider)
  Change = Data.define(:name, :label, :state)

  attr_reader :run, :credits

  def self.of(run)
    self.for([ run ]).fetch(run.id)
  end

  def self.for(runs)
    ids = runs.map(&:id)
    calls = RubyLLM::ActiveRecord::ToolCall.where(message: Message.where(chat_id: ids)).includes(:result, message: :chat).order(:id)
    decisions = ::Decision.for(calls).group_by { it.chat.id }
    credits = CreditCharge.where(chat_id: ids).group(:chat_id).sum(:amount)
    connections = User.where(id: runs.map(&:creator_id).uniq).index_by(&:id).transform_values { it.available_connections.to_a }
    last_said = Message.where(id: Message.where(chat_id: ids).where.not(role: "system").group(:chat_id).select(Message.arel_table[:id].maximum)).index_by(&:chat_id)
    deciders_by_agent = runs.select(&:agent_id).uniq(&:agent_id).to_h { [ it.agent_id, it.deciders ] }
    runs.index_by(&:id).transform_values do |run|
      new(run, call_decisions: decisions.fetch(run.id, []), credits: credits.fetch(run.id, 0), connections: connections.fetch(run.creator_id), last_said: last_said[run.id],
        deciders: deciders_by_agent.fetch(run.agent_id) { run.deciders })
    end
  end

  def initialize(run, call_decisions:, credits:, connections:, last_said:, deciders:)
    @run, @call_decisions, @credits, @connections, @last_said, @deciders = run, call_decisions, credits, connections, last_said, deciders
    @tool_calls = call_decisions.map(&:tool_call)
  end

  def decider?(user)
    @deciders.include?(user)
  end

  def awaiting_decision_from?(user)
    run.waiting_for_approval? && decider?(user) && @call_decisions.any?(&:awaiting?)
  end

  def stopped?
    run.idle? && @last_said&.stops_the_reply?
  end

  def activity
    @activity ||= Chat::ToolActivity.new(@tool_calls, connections: @connections, chat: run, decisions: @call_decisions.index_by(&:id), running: run.responding?)
  end

  def decisions
    @decisions ||= @call_decisions.filter_map do |decision|
      state = if decision.awaiting? then :waiting
      elsif decision.asked_person? then answer_state(decision)
      elsif decision.server_question_declined? then :denied
      elsif decision.server_question_answered? then :approved
      elsif decision.approved? then :approved
      elsif decision.denied? then :denied
      end
      Decision.new(label: tool_label(decision.tool_call.name), state: state, decider: decision.decided_by&.name) if state
    end
  end

  def changes
    @changes ||= @call_decisions.select(&:changed_without_asking?).map(&:tool_call).map do |tool_call|
      Change.new(name: tool_source(tool_call.name)&.display_name, label: tool_label(tool_call.name), state: change_state(tool_call))
    end
  end

  def approved?
    decisions.any? { it.state == :approved }
  end

  def running_call
    if run.responding?
      @call_decisions.reverse.find { it.tool_call.result.nil? && !it.denied? && !it.awaiting? }&.tool_call
    end
  end

  def watched_connection
    if run.triggered_by_watch? && (id = run.agent&.watch_connection_id)
      @connections.find { it.id == id }
    end
  end

  def connection_named(name)
    @connections.find { it.display_name == name }
  end

  def stage(name)
    case name
    when :trigger then :done
    when :working then run.responding? ? :current : :done
    when :asking
      if run.waiting_for_approval? then :current
      elsif decisions.any? then :done
      elsif run.responding? then :pending
      else :skipped
      end
    when :finished
      if run.failed? then :failed
      elsif run.idle? then :done
      else :pending
      end
    end
  end

  private
    def answer_state(decision)
      (decision.question_dismissed? ? :denied : :approved) if decision.decided_by_id
    end

    def change_state(tool_call)
      result = tool_call.result

      if result.nil? then run.responding? ? :running : :unfinished
      elsif result.tool_error_message then :failed
      else :done
      end
    end

    def tool_label(tool_name)
      Chat::Approvals.tool_label(tool_name, source: tool_source(tool_name))
    end

    def tool_source(tool_name)
      @connections.find { it.owns_tool?(tool_name) }
    end
end
