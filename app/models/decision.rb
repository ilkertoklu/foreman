class Decision
  KINDS = { change: "Change", draft: "Draft", question: "Question" }.freeze
  DRAFT_WORDS = %w[ send reply forward comment post draft note ].freeze
  TARGET_KEYS = %w[ channel channel_name to recipient recipients chat_id issue_key work_item_iid merge_request_iid number
    issue_number pull_number pullNumber project_id project repository url subject title path name ].freeze
  ISSUE_NUMBER_KEYS = %w[ number iid issue_number pull_number ].freeze
  DRAFT_TEXT_KEYS = %w[ body text message content comment note ].freeze
  ARGUMENT_LABELS = {
    "title" => "Title", "subject" => "Subject", "body" => "Body", "text" => "Body", "message" => "Message",
    "content" => "Content", "description" => "Description", "comment" => "Comment", "note" => "Note", "name" => "Name",
    "to" => "To", "recipient" => "Recipient", "recipients" => "Recipients", "cc" => "Cc", "bcc" => "Bcc",
    "email" => "Email", "channel" => "Channel", "channel_name" => "Channel", "chat_id" => "Chat",
    "project" => "Project", "project_id" => "Project", "repository" => "Repository", "issue_key" => "Issue",
    "work_item_iid" => "Work item", "merge_request_iid" => "Merge request", "number" => "Number",
    "url" => "URL", "path" => "Path", "folder" => "Folder", "file_name" => "File name", "filename" => "File name",
    "labels" => "Labels", "status" => "Status", "assignee" => "Assignee", "assignees" => "Assignees",
    "date" => "Date", "due_date" => "Due date", "start" => "Start", "end" => "End",
    "location" => "Location", "query" => "Query", "internal" => "Internal"
  }.freeze

  attr_reader :tool_call, :chat, :snoozed_until

  def self.kind_for(tool_call, chat: tool_call.message.chat)
    action = chat.tool_source(tool_call.name)&.server_tool_name(tool_call.name) || tool_call.name

    if tool_call.asked_person? || tool_call.server_question_waiting?
      :question
    elsif action.split(/[^a-z]+/).intersect?(DRAFT_WORDS)
      :draft
    else
      :change
    end
  end

  def self.draft_text_key(tool_call, chat: tool_call.message.chat)
    return unless kind_for(tool_call, chat: chat) == :draft

    tool_call.arguments.find { |key, value| DRAFT_TEXT_KEYS.include?(key) && value.is_a?(String) && value.present? }&.first
  end

  def self.fields_of(arguments)
    fields = arguments.sort_by.with_index { |(key, _), index| [ TARGET_KEYS.index(key) || TARGET_KEYS.size, index ] }
    labels = fields.map { |key, _| argument_label(key) }
    fields.zip(labels).map { |(key, value), label| [ labels.count(label) > 1 ? "#{label} (#{key})" : label, key, value ] }
  end

  def self.argument_label(key)
    ARGUMENT_LABELS.fetch(key) { ToolTitle.field(key) || key.to_s }
  end

  def self.issue_number?(key, value)
    key.to_s.underscore.then { ISSUE_NUMBER_KEYS.include?(it) || it.end_with?("_iid") } && value.to_s.match?(/\A\d+\z/)
  end

  def self.broadcast_for(chat)
    chat.deciders.each { broadcast_to(it) }
  end

  def self.broadcast_to(user)
    Turbo::StreamsChannel.broadcast_replace_later_to [ user, :decisions ], targets: ".decisions-count", partial: "decisions/count", locals: { count: user.decisions_waiting_count },
      attributes: { data: { sent_at: SendOrder.now } }
    Turbo::StreamsChannel.broadcast_refresh_later_to [ user, :decision_queue ]
  end

  def self.count_stream_for(user)
    sent_at = SendOrder.now
    Turbo::StreamsChannel.turbo_stream_action_tag :replace, targets: ".decisions-count",
      template: ApplicationController.render(partial: "decisions/count", locals: { count: user.decisions_waiting_count }), data: { sent_at: sent_at }
  end

  def initialize(tool_call, snoozed_until: nil)
    @tool_call, @chat, @snoozed_until = tool_call, tool_call.message.chat, snoozed_until
  end

  def id
    tool_call.id
  end

  def kind
    @kind ||= self.class.kind_for(tool_call, chat: chat)
  end

  def kind_label
    KINDS.fetch(kind)
  end

  def source_name
    chat.run? && chat.agent ? chat.agent.name : chat.display_title
  end

  def origin
    if chat.run? then "Agent"
    elsif chat.teams_conversation then "Teams"
    elsif chat.whatsapp_conversation then "WhatsApp"
    end
  end

  def question
    @question ||= Chat::Question.new(tool_call) if tool_call.asked_person?
  end

  def server_question
    @server_question ||= Chat::ServerQuestion.new(tool_call, chat: chat) if tool_call.server_question_waiting?
  end

  def proposal
    @proposal ||= Agent::Proposal.new(tool_call) if tool_call.proposed_agent?
  end

  def approval?
    question.nil? && server_question.nil?
  end

  def fields
    self.class.fields_of(tool_call.edited_arguments)
  end

  def editable_draft?
    self.class.draft_text_key(tool_call, chat: chat).present?
  end

  def reason_for_asking
    chat.reason_for_asking_about(tool_call)
  end

  def words_when_asking
    tool_call.message.content.presence
  end

  def summary
    if question
      question.text
    elsif server_question
      server_question.text
    elsif proposal
      proposal.summary
    elsif source = chat.tool_source(tool_call.name)
      source.tool_title(tool_call.name)
    else
      chat.tool_label(tool_call.name).upcase_first
    end
  end

  def target
    return if question || server_question || proposal

    arguments = tool_call.arguments
    key = TARGET_KEYS.find { arguments[it].present? } if arguments.is_a?(Hash)
    return unless key

    value = arguments[key]
    self.class.issue_number?(key, value) ? "##{value}" : Array(value).join(", ")
  end

  def waiting_since
    tool_call.created_at
  end

  def snoozed?
    snoozed_until.present?
  end

  def snooze(by:)
    Snooze.find_or_initialize_by(user: by, tool_call: tool_call).update!(snoozed_until: Snooze::DURATION.from_now)
    self.class.broadcast_to(by)
  end

  def ==(other)
    other.is_a?(Decision) && other.id == id
  end
end
