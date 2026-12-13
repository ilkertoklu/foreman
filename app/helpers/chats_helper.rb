module ChatsHelper
  AGENT_REQUEST = "Set up an agent for me: "

  SNIPPET_LENGTH = 160

  def chat_context(chat, mine:)
    agent_in_crumbs = chat.run? && chat.agent
    [
      (safe_join([ "Side chat about ", link_to(chat.main_chat.display_title, chat.main_chat, class: "link") ]) if chat.side_chat? && !framed_in_panel?),
      (link_to(chat.project.name, chat.project, class: "link") if chat.project && !mine && agent_in_crumbs),
      (chat.creator.name unless mine),
      (link_to_if(chat.agent.accessible_to?(Current.user), chat.agent.name, chat.agent, class: "link") if chat.agent && !agent_in_crumbs),
      (tag.span("Rehearsal", class: "badge badge--outline") if chat.rehearsal?),
      (tag.span("Read-only", class: "badge badge--outline") unless mine)
    ].compact
  end

  def chat_row_credit(chat, *context)
    context = context.compact
    safe_join [
      (tag.span(safe_join(context, " · "), class: "chats__context") if context.any?),
      tag.span(safe_join([ ("·" if context.any?), time_ago_short(chat.updated_at) ].compact, " "), class: "chats__time")
    ].compact
  end

  def chats_by_period(chats, pinned_first: false)
    chats.group_by { pinned_first && it.pinned? ? "Pinned" : chat_period(it) }
  end

  def chat_permissions_summary(chat)
    allowed = chat.loosened_tool_names
    "#{pluralize(allowed.size, "action")} allowed" if chat.permits_ask? && allowed.any?
  end

  def waiting_status(wait, announced: false)
    if wait.connection?
      connection_waiting_status(wait, announced: announced)
    elsif wait.yours? && wait.question?
      announced ? "A question is waiting for your answer." : "Waiting for your answer."
    elsif wait.yours?
      announced ? "An action is waiting for your approval." : "Waiting for your approval."
    elsif announced
      wait.question? ? "A question is waiting for #{one_of(wait.deciders)} to answer." : "An action is waiting for #{one_of(wait.deciders)} to approve."
    else
      "Waiting for #{one_of(wait.deciders)} to #{wait.question? ? "answer" : "approve"} before it can go on."
    end
  end

  def connection_waiting_status(wait, announced:)
    if wait.yours?
      announced ? "Waiting for you to connect a tool." : "Connect the tool above to go on."
    else
      announced ? "Waiting for #{one_of(wait.deciders)} to connect a tool." : "Waiting for #{one_of(wait.deciders)} to connect the tool before it can go on."
    end
  end

  CHAT_LIST_NAMES = { "mine" => "My chats", "all" => "All chats", "archived" => "Archived chats" }.freeze

  def agent_request
    AGENT_REQUEST
  end

  def with_support_email_linked(text)
    email = Rails.application.config.x.support_email
    parts = text.to_s.split(email, -1)
    safe_join parts.zip(Array.new(parts.size - 1) { mail_to(email, class: "link") }).flatten.compact
  end

  def chat_list_name(list)
    CHAT_LIST_NAMES.fetch(list)
  end

  def default_chat_list?(list)
    list == ChatsController::DEFAULT_CHAT_LIST
  end

  def chat_period(chat)
    date = chat.updated_at.to_date
    if date == Date.current then "Today"
    elsif date == Date.yesterday then "Yesterday"
    elsif date > 7.days.ago.to_date then "Last 7 days"
    elsif date > 30.days.ago.to_date then "Last 30 days"
    else l(date, format: "%B %Y")
    end
  end

  def prompts_to_ask(user)
    user.starter_prompts.presence || StarterPrompt::EVERYDAY
  end

  def highlight_terms(text, query)
    terms = Message.search_terms(query)
    return text if terms.empty?

    pattern = Regexp.union(terms.map { Regexp.new(Regexp.escape(it), Regexp::IGNORECASE) })
    marks = text.scan(pattern).map { tag.mark(it, class: "search__match") }
    safe_join text.split(pattern, -1).zip(marks).flatten.compact
  end

  def search_snippet(text, query)
    highlight_terms(Message.excerpt(text, query, length: SNIPPET_LENGTH), query)
  end
end
