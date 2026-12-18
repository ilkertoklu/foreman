require "test_helper"

class Agents::ApproversControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @agent = agents(:daily_summary)
  end

  test "the creator names the agent's approvers" do
    patch agent_approvers_path(@agent), params: { approvers: { user_ids: [ "", @amy.id, @mike.id ] } }

    assert_redirected_to agent_path(@agent)
    assert_equal [ @amy, @mike ], @agent.approvers.reload
  end

  test "an agent always has an approver" do
    patch agent_approvers_path(@agent), params: { approvers: { user_ids: [ "" ] } }

    assert_equal "Choose at least one approver.", flash[:alert]
    assert_equal [ @amy ], @agent.approvers.reload
  end

  test "someone from another account can't be named" do
    patch agent_approvers_path(@agent), params: { approvers: { user_ids: [ users(:zoe_globex).id ] } }

    assert_equal [ @amy ], @agent.approvers.reload
  end

  test "an approver doesn't change who approves for someone else's agent" do
    @agent.update_approvers [ @amy, @mike ]
    sign_in_as identities(:mike)

    patch agent_approvers_path(@agent), params: { approvers: { user_ids: [ @mike.id ] } }

    assert_response :not_found
    assert_equal [ @amy, @mike ], @agent.approvers.reload
  end

  test "the page names the approvers and says whose account the tools use, and an approver's view of the page leaves them out" do
    agent = @mike.agents.create!(name: "Tickets", instructions: "Open ticket", model: "fake:fake-model")
    mike_tools = connect_fake_tools(@mike)
    agent.update!(connection_ids: [ mike_tools.id ])
    agent.update_approvers [ @amy, @mike ]

    get agent_path(agent)
    assert_select "#approvers", count: 0
    assert_select "#runs"

    sign_in_as identities(:mike)
    get agent_path(agent)
    assert_select "#approvers_title", "Approvers"
    assert_select "#approvers li", /Amy Young/
    assert_select "#approvers li", /Mike Davis/
    assert_select "#agent_card_uses li", /#{mike_tools.display_name}/
    assert_select "#agent_card_uses .agent-facts__note", "Uses Mike Davis’s account and asks its approvers before making changes."
    assert_select "#approvers button", text: "Change"
  end

  test "the approvers dialog lists the chosen people first, each group by name, under a search that has focus when it opens" do
    @agent.update_approvers [ @mike ]

    get agent_path(@agent)

    chosen, others = @agent.possible_approvers.partition { it == @mike }
    assert_equal (chosen + others).map(&:name), css_select("#approvers dialog fieldset label").map { it.text.delete_suffix(" · you") }
    assert_select "#approvers dialog input#approvers_search[type=search][autofocus]:not([name])"
  end

    test "with changes off for the account, connections only read" do
    @agent.update!(connection_ids: [ connect_fake_tools(@amy).id ])
    accounts(:acme).update!(changes_disabled: true)

    get agent_path(@agent)

    assert_select "#agent_card_uses .agent-facts__note", "Uses Amy Young’s account and only reads."
    assert_select "#approvers button", "Change"
  end

  test "an approver sees the agent's page and its runs, a teammate who isn't one doesn't" do
    sign_in_as identities(:mike)
    get agent_path(@agent)
    assert_response :not_found

    @agent.update_approvers [ @amy, @mike ]
    get agent_path(@agent)
    assert_response :success
    assert_select "#runs"
    assert_select "form[action=?]", agent_runs_path(@agent), count: 0
  end
end
