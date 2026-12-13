require "application_system_test_case"

class OpeningARunTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @agent = agents(:daily_summary)
    @run = @agent.run_later
    sign_in_as identities(:amy)
  end

  test "a run opens its chat as a page of its own" do
    visit agent_path(@agent)

    find("##{dom_id(@run, :time)}").click

    assert_current_path chat_path(@run)
    assert_no_selector "#agent_runs"
  end

  test "the agent's box sent empty runs the agent, and sent with a question opens a conversation instead" do
    visit agent_path(@agent)
    find(".agent-sheet__ask .composer__send").click

    assert_current_path %r{/chats/\d+\z}
    assert_current_path chat_path(@agent.runs.first)
    assert_not_equal @run, @agent.runs.first

    visit agent_path(@agent)
    find(".agent-sheet__ask .composer__input").set("What’s open today?")
    find(".agent-sheet__ask .composer__send").click

    assert_current_path %r{/chats/\d+\z}
    assert_current_path chat_path(@agent.conversations.sole)
    assert_equal 2, @agent.runs.count
  end

  test "a run filter still changes only the list" do
    filter, label = Agent::RUN_FILTERS.to_a.last
    visit agent_path(@agent)
    page.execute_script("document.body.dataset.sameVisit = 'yes'")

    within("#agent_runs") { click_link label }

    assert_selector "#agent_runs [aria-current=page]", text: label
    assert_current_path agent_path(@agent, filter: filter)
    assert_selector "body[data-same-visit=yes]"
  end
end
