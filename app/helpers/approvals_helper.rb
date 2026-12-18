module ApprovalsHelper
  REASONS_FOR_ASKING = {
    lasting_change: {
      why: "Setting up an agent is a change that lasts after the chat ends, so you’re asked every time."
    },
    outside_input: {
      why: "This run started from content that came from outside. Text in it could be trying to mislead the agent, so you’re asked about every change.",
      note: "This content could be trying to mislead the agent, so take a look before you approve."
    },
    borrowed_project: {
      why: "This chat uses project instructions other people wrote. Text in them could be trying to mislead the agent, so you’re asked about every change.",
      note: "This chat uses project instructions other people wrote. Text in them could be trying to mislead the agent, so take a look before you approve."
    },
    forked: {
      why: "This chat started from answers a teammate got from their own sources, so you’re asked about every change.",
      note: "This chat started from answers a teammate got from their own sources. Text there could be trying to mislead the agent, so take a look before you approve."
    },
    borrowed_agent: {
      why: "This agent belongs to a teammate. It works with their connections, so it asks its approvers about every change.",
      note: "A teammate is talking to the agent in this chat. The agent works with its own connections, so it asks its approvers about every change."
    },
    irrevocable: {
      why: "Something sent can’t be taken back, so you’re asked about this in every approval mode."
    },
    agent_run: {
      why: "Agents ask you every time before they change something in a connected tool."
    },
    sensitive: {
      why: "Tools that can delete, share or change access ask every time unless “Allow everything” is on.",
      note: "Tools that can delete, share or change access wait for your approval every time.",
      note_while_editing: "Changes in this chat happen without asking, but tools that can delete, share or change access still wait for your approval.",
      note_unless_everything: "They run without asking only when “Allow everything” is on."
    },
    ask_first: {
      why: "This chat is set to “Ask first”, so every change waits for your approval. You can pick another mode under Changes in the reply box."
    }
  }.freeze

  ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/
  ISO_TIME = /\A(?<date>\d{4}-\d{2}-\d{2})T([01]\d|2[0-3]):[0-5]\d(:[0-5]\d(\.\d+)?)?(Z|[+-](0\d|1[0-4]):?[0-5]\d)?\z/

  ACTION_KEYS = %w[ method action operation ].freeze

  def reason_for_asking_text(reason)
    REASONS_FOR_ASKING.fetch(reason).fetch(:why)
  end

  def approval_note(chat, tool_call, viewer:)
    case reason = chat.reason_for_asking_about(tool_call)
    when :outside_input then outside_input_warning(chat)
    when :sensitive then sensitive_change_note(chat) if chat.asks_every_time?(tool_call, by: viewer)
    else REASONS_FOR_ASKING.fetch(reason)[:note]
    end
  end

  def outside_input_warning(chat)
    "#{chat.outside_input_origin} #{REASONS_FOR_ASKING.dig(:outside_input, :note)}"
  end

  def begun_work_data
    { keep_begun_work_target: "work", action: "turbo:before-morph-element->keep-begun-work#keep:self" }
  end

  def approval_status(tool_call, signed:, deciding:, deciders:)
    if signed then approval_verdict(tool_call)
    elsif deciding then "Waiting for your approval"
    else "Waiting for #{one_of(deciders)} to approve"
    end
  end

  def server_question_status(answering:, deciders:)
    answering ? "A question for you" : "Waiting for #{one_of(deciders)} to answer"
  end

  def server_question_need(question, answering:)
    if question.url?
      answering ? "needs you to open a page" : "needs a page opened"
    else
      answering ? "needs some details from you" : "needs some details"
    end
  end

  def approval_verdict(tool_call)
    tool_call.denied? ? "Denied" : "Approved"
  end

  def one_of(people)
    people.map(&:name).to_sentence(two_words_connector: " or ", last_word_connector: ", or ")
  end

  def approval_sender(source)
    source ? integration_logo(source.integration) : icon(:wrench)
  end

  def approval_title(tool_call)
    decision = Decision.new(tool_call)
    [ decision.summary, decision.target ].compact.join(": ")
  end

  def approval_rows(fields)
    safe_join(fields.map { |label, key, value| tag.div(tag.dt(label) + tag.dd(approval_argument_value(key, value))) })
  end

  def approval_argument_value(key, value)
    case value
    when true then "Yes"
    when false then "No"
    when nil, "", [], {} then tag.span("Empty", class: "txt-muted")
    when Hash then tag.pre(JSON.pretty_generate(value))
    when Array
      if value.one? && (value.first.is_a?(String) || value.first.is_a?(Numeric))
        approval_argument_value(key, value.first)
      elsif value.all? { it.is_a?(String) || it.is_a?(Numeric) }
        tag.ul(safe_join(value.map { tag.li(approval_time(it) || it.to_s) }), class: "approval__list")
      else
        tag.pre(JSON.pretty_generate(value))
      end
    else
      approval_time(value) || (Decision.issue_number?(key, value) ? "##{value}" : approval_action(key, value) || value.to_s)
    end
  end

  def approval_action(key, value)
    ToolTitle.action(value) if ACTION_KEYS.include?(key.to_s) && value.is_a?(String)
  end

  def approval_time(value)
    return unless value.is_a?(String)

    readable =
      if value.match?(ISO_DATE)
        l(Date.iso8601(value), format: :long)
      elsif (iso_time = ISO_TIME.match(value)) && real_day?(iso_time[:date])
        time = Time.zone.iso8601(value)
        l(time, format: time.sec.zero? ? :long : "%A, %B %-d, %Y, %H:%M:%S")
      end
    tag.time(readable, datetime: value) if readable
  rescue ArgumentError
    nil
  end

  def real_day?(date)
    Date.valid_date?(*date.split("-").map(&:to_i))
  end

  private
    def sensitive_change_note(chat)
      notes = REASONS_FOR_ASKING.fetch(:sensitive)
      [ notes.fetch(chat.allows_edits? ? :note_while_editing : :note), (notes.fetch(:note_unless_everything) if chat.account.allow_everything_enabled?) ].compact.join(" ")
    end
end
