require "test_helper"

class Decisions::SnoozesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    @user = users(:dana_globex)
  end

  test "snoozing sends the decision to the snoozed tab for an hour and opens the next" do
    freeze_time
    snoozed, following = ruby_llm_tool_calls(:ticket_request, :support_tickets_run)

    post decision_snooze_path(snoozed)

    assert_redirected_to decisions_path(selected: following.id)
    follow_redirect!
    assert_select ".decision-row", 2
    assert_select ".decision-row[aria-current=true][href=?]", decisions_path(selected: following.id)
    assert_select ".decisions-queue__view", text: /Snoozed\s+1/

    get decisions_path(view: "snoozed")
    assert_select ".decision-row[aria-current=true][href=?] .decision-row__note", decisions_path(selected: snoozed.id, view: "snoozed"), /Snoozed until/
    assert_equal 1.hour.from_now, Decision::Snooze.find_by!(user: @user, tool_call: snoozed).snoozed_until
  end

  test "snoozing or skipping in Snoozed keeps you in Snoozed, on the next snoozed decision" do
    first, second = ruby_llm_tool_calls(:ticket_request, :support_tickets_run)
    post decision_snooze_path(first)
    post decision_snooze_path(second)

    get decisions_path(selected: first.id, view: "snoozed")
    assert_select "a[aria-keyshortcuts=S][href=?]", decisions_path(selected: second.id, view: "snoozed"), /Skip/

    post decision_snooze_path(first)
    assert_redirected_to decisions_path(selected: second.id, view: "snoozed")
    follow_redirect!
    assert_select "##{dom_id(second, :decision)}"
    assert_select ".decisions-queue__view[aria-current=page]", /Snoozed\s+2/
  end

  test "snoozing the last waiting decision leaves you in Now, which says nothing waits" do
    first, second, last = ruby_llm_tool_calls(:ticket_request, :support_tickets_run, :weekly_report_run)
    post decision_snooze_path(first)
    post decision_snooze_path(second)

    post decision_snooze_path(last)

    assert_redirected_to decisions_path
    follow_redirect!
    assert_select ".decisions-queue__view[aria-current=page]", /Now\s+0/
    assert_select ".decisions__none .empty__title", "No decisions are waiting for you right now"
  end
end
