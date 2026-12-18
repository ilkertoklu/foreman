class Chat::Question
  MAX_OPTIONS = 5
  QUESTION_LIMIT = 300
  LABEL_LIMIT = 120
  THEN_LIMIT = 300
  REASON_LIMIT = 500
  ANSWER_LIMIT = 1000
  DISMISSED = "The person closed the question without answering. Don’t pick one of the options yourself. Carry on without that step, " \
    "or say briefly why you can’t."

  Option = Data.define(:number, :label, :then, :recommended) do
    alias_method :recommended?, :recommended
  end

  attr_reader :tool_call

  def self.waiting_in(chat)
    if chat.waiting_for_approval? && (calls = chat.undecided_tool_calls.order(:id).to_a).any? && calls.all? { Decision.new(it, chat: chat).asked_person? }
      new(calls.first)
    end
  end

  def self.problem_with(arguments)
    arguments = arguments.to_h.stringify_keys
    question, options, recommended, reason, answer_by = arguments.values_at(*%w[ question options recommended reason answer_by ])
    options = options.map { it.is_a?(Hash) ? it.stringify_keys : it } if options.is_a?(Array)

    if !question.is_a?(String) || question.strip.empty?
      "the question is empty."
    elsif question.strip.length > QUESTION_LIMIT
      "the question must be #{QUESTION_LIMIT} characters or fewer."
    elsif !options.is_a?(Array) || !options.size.between?(2, MAX_OPTIONS)
      "it needs between 2 and #{MAX_OPTIONS} options."
    elsif options.any? { !it.is_a?(Hash) || !it["label"].is_a?(String) || it["label"].strip.empty? }
      "every option needs a label."
    elsif options.any? { it["label"].strip.length > LABEL_LIMIT }
      "option labels must be #{LABEL_LIMIT} characters or fewer."
    elsif options.any? { !optional_text?(it["then"], THEN_LIMIT) }
      "each option’s next step must be text of #{THEN_LIMIT} characters or fewer."
    elsif !(0...options.size).cover?(Integer(recommended.to_s, exception: false))
      "recommended must be the index of the option you recommend, counting from 0 (0 to #{options.size - 1})."
    elsif !optional_text?(reason, REASON_LIMIT)
      "the reason must be text of #{REASON_LIMIT} characters or fewer."
    elsif answer_by.present? && (!answer_by.is_a?(String) || answer_by_time(answer_by).nil?)
      "answer_by must be an ISO 8601 time with an offset, e.g. \"2026-11-24T16:00:00-05:00\"."
    end
  end

  def self.optional_text?(value, limit)
    value.nil? || (value.is_a?(String) && value.strip.length <= limit)
  end

  def self.answer_by_time(value)
    Time.zone.iso8601(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  def initialize(tool_call = nil, arguments: tool_call.arguments, given: nil)
    @tool_call, @arguments, @given = tool_call, arguments.to_h.stringify_keys, given.to_h
  end

  def chat
    @chat ||= tool_call.message.chat
  end

  def text
    arguments["question"].to_s.strip
  end

  def options
    @options ||= Array(arguments["options"]).each_with_index.map do |option, index|
      option = option.to_h.stringify_keys
      Option.new(number: index + 1, label: option["label"].to_s.strip, then: option["then"].to_s.strip.presence, recommended: index == recommended_index)
    end
  end

  def recommended
    options.find(&:recommended?)
  end

  def reason
    arguments["reason"].to_s.strip.presence if recommended
  end

  def answer_by
    self.class.answer_by_time(arguments["answer_by"])
  end

  def overdue?
    answer_by&.past? || false
  end

  def answer(choice: nil, text: nil, by: chat.creator)
    if (option = option_numbered(choice))
      chat.answer_question(tool_call, { choice: option.number.to_s }, by: by)
    elsif (text = text.to_s.squish.first(ANSWER_LIMIT)).present?
      chat.answer_question(tool_call, { text: text }, by: by)
    else
      false
    end
  end

  def fields
    numbers = options.map { it.number.to_s }
    proc do
      string :choice, enum: numbers, required: false
      string :text, required: false
    end
  end

  def result_for(choice: nil, text: nil)
    if (option = option_numbered(choice))
      [ "The person chose option #{option.number}: #{option.label}.", ("The next step you wrote for this option: #{option.then}" if option.then) ].compact.join(" ")
    else
      "Instead of picking an option, the person wrote: #{text.to_s.squish.first(ANSWER_LIMIT)}"
    end
  end

  def given_answer
    option_numbered(given["choice"])&.label || given["text"].presence
  end

  def sources_for(viewer)
    Chat::ToolActivity::Turns.new(chat, viewer: viewer).sources_of(tool_call.message)
  end

  def to_plain_text
    [ text, *options.map { "#{it.number}. #{it.label}#{" (recommended)" if it.recommended?}" } ].join("\n")
  end

  def url
    "#{chat.url}##{ActionView::RecordIdentifier.dom_id(tool_call)}"
  end

  private
    attr_reader :arguments, :given

    def option_numbered(choice)
      options.find { it.number.to_s == choice.to_s }
    end

    def recommended_index
      Integer(arguments["recommended"], exception: false)
    end
end
