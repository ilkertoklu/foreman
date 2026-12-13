require "application_system_test_case"

class AgentInstructionsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @agent = agents(:daily_summary)
    sign_in_as identities(:amy)
  end

  test "long instructions show their first lines until opened, and close again from the keyboard" do
    @agent.update!(instructions: Array.new(12) { "#{it + 1}. Sort the open support tickets by priority and sum up each one in a sentence." }.join("\n\n"))
    visit agent_path(@agent)

    toggle = find("button[aria-controls=agent_instructions][aria-expanded=false]", text: "Show all")
    assert_instructions_cut_short

    toggle.click
    assert_selector "button[aria-expanded=true]", text: "Show less"
    assert_instructions_whole

    toggle.send_keys :enter
    assert_selector "button[aria-expanded=false]:focus", text: "Show all"
    assert_instructions_cut_short
  end

  test "long instructions fold on a phone too" do
    page.current_window.resize_to 390, 844
    @agent.update!(instructions: Array.new(5) { "Sort the open support tickets by priority and sum up each one in a sentence." }.join("\n\n"))
    visit agent_path(@agent)

    assert_button "Show all"
    assert_instructions_cut_short
  end

  private
    def assert_instructions_cut_short
      assert_eventually("The instructions show whole") { instructions_cut_short? }
    end

    def assert_instructions_whole
      assert_eventually("The instructions are cut short") { !instructions_cut_short? }
    end

    def instructions_cut_short?
      page.evaluate_script("(el => el.scrollHeight > el.clientHeight)(document.getElementById('agent_instructions'))")
    end
end
