module FirstAgentsHelper
  def first_agent_start_label(first_agent)
    first_agent.missing_tools.any? ? "Connect #{missing_tools_to_connect(first_agent)}, then start" : "Start"
  end

  def first_agent_note(agent)
    timing = agent.watching? ? "Runs once now, then on its own whenever something new comes in." : "Runs once now, then on its own at the times you choose."
    rate = credits_per_answer(agent.chat_model)

    safe_join [ tag.span(timing), (tag.span("#{rate}.") if rate) ].compact
  end

  def first_agent_time_label(agent)
    "#{Agent::Scheduled::FREQUENCIES.fetch(agent.frequency)} at"
  end
end
