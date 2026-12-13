module AgentsHelper
  RECIPE_LOGOS_SHOWN = 2
  INSTRUCTION_LINES_WORTH_FOLDING = 3
  CHARACTERS_ON_THE_WIDEST_INSTRUCTION_LINE = 90

  RUN_STATE_TONES = { "idle" => :finished, "responding" => :busy, "failed" => :failed }.freeze

  TRIGGER_CHOICE_MARKS = {
    "schedule" => :clock, "manual" => :play, "gmail" => :gmail, "outlook" => :outlook, "teams" => :teams, "google_drive" => :google_drive,
    "jira" => :atlassian, "gitlab_mr" => :gitlab, "email" => :mail, "webhook" => :webhook, "watch" => :plug
  }.freeze

  EXAMPLE_REQUESTS = [
    "Draft follow-ups for HubSpot deals nobody has touched in a week",
    "When a price request arrives in Gmail, draft a reply to the customer",
    "Every morning at 8, sum up the day’s meetings and the emails waiting for a reply"
  ].freeze

  INSTRUCTION_EXAMPLES = [
    "Every weekday at 9, find open HubSpot deals with no activity for two weeks and draft a short follow-up email to each customer.",
    "When a price request arrives in Gmail, look up the sender’s company, check our price list, and draft a short, friendly reply.",
    "Every Friday at 16:00, read the merge requests merged this week and draft release notes in our usual voice."
  ].freeze

  def trigger_choice_mark(choice)
    brand_logo_or_framed_icon TRIGGER_CHOICE_MARKS.fetch(choice)
  end

  def example_agent_requests
    EXAMPLE_REQUESTS
  end

  def instruction_examples
    INSTRUCTION_EXAMPLES
  end

  def watch_tool_label(connection, tool)
    inputs = connection.tool_inputs(tool)
    "#{connection.tool_title(tool.name)}#{" (inputs: #{inputs.join(", ")})" if inputs.any?}"
  end

  def recipe_credits(setup, why: false)
    recipe = setup.recipe
    credits = [ recipe.trigger_name, *recipe.slots.map { recipe_slot_credit(it) }, (recipe_pick_reason(setup) if why) ]
    safe_join [ *credits.compact.map { tag.span(it, class: "recipe-card__credit") }, recipe_readiness(setup) ], " "
  end

  def recipe_readiness(setup)
    if setup.ready?
      tag.span "Ready", class: "recipe-card__credit recipe-card__state recipe-card__state--ready"
    else
      tag.span "Needs #{recipe_needs(setup.unconnected_slots)}", class: "recipe-card__credit recipe-card__state"
    end
  end

  def recipe_needs(slots)
    slots.map { it.kind? ? it.label.downcase : it.label }.to_sentence
  end

  def recipe_pick_reason(setup)
    if (tool = setup.missing_tools.first) then "Connect #{tool.name}"
    elsif (tool = setup.tools.find { setup.connected?(it) }) then "#{tool.name} connected"
    end
  end

  def recipe_slot_credit(slot)
    names = slot.integrations.map { slot_tool_name(it, slot.microsoft_service) }

    case names.size
    when 1 then slot.label
    when 2 then names.join(" or ")
    else tag.span("Any #{slot.label.downcase}", title: names.to_sentence(two_words_connector: " or ", last_word_connector: ", or "))
    end
  end

  def slot_tool_logo(integration, microsoft_service)
    integration_logo(integration, service: (microsoft_service if integration.key == "microsoft"))
  end

  def slot_tool_name(integration, microsoft_service)
    integration.key == "microsoft" && microsoft_service ? microsoft_service : integration.name
  end

  def recipe_tool_status(setup, tool)
    if setup.connected?(tool)
      tag.span "Connected", class: "recipe-setup__status recipe-setup__status--connected"
    else
      tag.span "Not connected", class: "recipe-setup__status"
    end
  end

  def recipe_start_label(setup)
    setup.missing_tools.any? ? "Connect #{missing_tools_to_connect(setup)}, then set it up" : "Set up the agent"
  end

  def recipe_try_label(setup)
    setup.missing_tools.any? ? "Connect #{missing_tools_to_connect(setup)} and try it" : "Try it"
  end

  def missing_tools_to_connect(setup)
    setup.missing_tools.map(&:name).to_sentence
  end

  def day_of_week_choices
    Agent::Scheduled::EVERY_DAY_OF_WEEK.each_with_index.to_a.rotate
  end

  def recipe_to_try_needs(setup)
    if (slot = setup.unconnected_slots.first)
      "Needs a #{slot.kind? ? slot.label.downcase : slot.label} connection"
    elsif setup.recipe.needs_tools?
      "The tools it needs are connected"
    else
      "Nothing to connect"
    end
  end

  def recipe_to_try_logos(setup)
    slot = setup.unconnected_slots.first || setup.slots.first
    tools = slot&.candidates.to_a
    tools.size > RECIPE_LOGOS_SHOWN ? [] : tools.map { slot_tool_logo(it, slot.microsoft_service) }
  end

  def agent_tools_summary(agent, viewer:)
    if (connections = agent.usable_connections).any?
      "#{connections.map(&:display_name).to_sentence}, #{agent.creator == viewer ? "on your behalf" : "on #{agent.creator.name}’s behalf"}"
    else
      "No tools"
    end
  end

  def agent_connection_role(agent)
    if agent.account.changes_disabled?
      "uses #{agent.creator.name}’s account and only reads"
    else
      "uses #{agent.creator.name}’s account and asks its approvers before making changes"
    end
  end

  def run_status(run, timeline, yours:)
    if run.waiting_for_approval? && yours
      agent_status "Waiting for you", :awaiting
    elsif timeline.stopped?
      agent_status "Stopped"
    else
      agent_status Chat::RUN_STATUSES.fetch(run.status), RUN_STATE_TONES[run.status]
    end
  end

  def agent_status(label, tone = nil, **options)
    tag.span label, class: [ "agent-status", ("agent-status--#{tone}" if tone) ], **options
  end

  def agent_uses(agent, viewer:)
    uses = if agent.shows_connections_to?(viewer)
      agent.usable_connections.map { [ integration_logo(it.integration), it.display_name ] }
    else
      agent.shared_integrations.map { [ integration_logo(it), it.name ] }
    end
    agent.web_search? ? uses << [ icon(:globe), "Web search" ] : uses
  end

  def agent_state(agent)
    if agent.paused? && agent.creator.deactivated? then "Paused because #{agent.creator.name} left the account"
    elsif agent.paused? then "Paused"
    elsif agent.next_scheduled_run_at then "Next run #{l(agent.next_scheduled_run_at, format: :short)}"
    elsif !agent.last_run&.failed? then agent_last_run_line(agent)
    end
  end

  def agent_instruction_layers_note(agent, viewer:)
    layers = []
    layers << "your" if agent.creator == viewer && viewer.instructions.present?
    layers << "the #{agent.project.name} project’s" if agent.project&.instructions.present?
    layers << "#{agent.account.name}’s" if agent.account.instructions.present?
    "It also follows #{layers.to_sentence} instructions." if layers.any?
  end

  def agent_first_run_note(agent)
    if agent.paused? then "Paused. It starts running once you resume it."
    else
      [ agent_first_trigger_note(agent), agent_other_addresses_note(agent) ].compact.join(" ")
    end
  end

  def agent_first_trigger_note(agent)
    if agent.next_scheduled_run_at
      "Next run #{l(agent.next_scheduled_run_at, format: :short)}."
    else
      "Runs #{agent.trigger_summary.downcase_first}."
    end
  end

  def agent_other_addresses_note(agent)
    if agent.accepts_addresses?
      case agent.trigger
      when "email" then "It also runs on requests to its webhook address."
      when "webhook" then "It also runs on emails to its email address."
      else "It also runs on emails and requests to its email and webhook addresses."
      end
    end
  end

  def instructions_worth_folding?(agent)
    agent.instructions.to_s.each_line.sum { it.length.fdiv(CHARACTERS_ON_THE_WIDEST_INSTRUCTION_LINE).ceil } > INSTRUCTION_LINES_WORTH_FOLDING
  end

  AGENT_LIST_NAMES = { "all" => "All agents", "mine" => "My agents" }.freeze

  def agent_list_name(list)
    AGENT_LIST_NAMES.fetch(list)
  end

  def agent_lists
    AgentsController::AGENT_LISTS
  end

  def default_agent_list?(list)
    list == AgentsController::DEFAULT_AGENT_LIST
  end

  def agent_row_credit(agent)
    safe_join [ agent.trigger_summary, agent_last_run_credit(agent.last_run) ], " · "
  end

  def agent_last_run_credit(run)
    if run.nil? then "hasn’t run yet"
    elsif run.failed? then tag.span(safe_join([ "failed ", time_ago(run.created_at) ]), class: "agent-row__failed")
    else safe_join [ "ran ", time_ago(run.created_at) ]
    end
  end

  def agent_row_path(agent)
    agent.last_run&.failed? ? agent_path(agent, anchor: dom_id(agent.last_run)) : agent_path(agent)
  end

  def agent_last_run_line(agent)
    if (run = agent.last_run)
      safe_join [ "Last run ", time_ago(run.created_at) ]
    else
      "Hasn’t run yet"
    end
  end
end
