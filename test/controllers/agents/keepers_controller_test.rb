require "test_helper"

class Agents::KeepersControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @agent = agents(:daily_summary)
  end

  test "the creator names who looks after the agent" do
    patch agent_keepers_path(@agent), params: { keepers: { user_ids: [ "", @amy.id, @mike.id ] } }

    assert_redirected_to agent_path(@agent)
    assert_equal [ @amy, @mike ], @agent.keepers.reload
  end

  test "an agent always has someone to look after it" do
    patch agent_keepers_path(@agent), params: { keepers: { user_ids: [ "" ] } }

    assert_equal "Choose at least one approver.", flash[:alert]
    assert_equal [ @amy ], @agent.keepers.reload
  end

  test "someone from another account can't be named" do
    patch agent_keepers_path(@agent), params: { keepers: { user_ids: [ users(:zoe_globex).id ] } }

    assert_equal [ @amy ], @agent.keepers.reload
  end

  test "a keeper doesn't change who looks after someone else's agent" do
    @agent.keep_by [ @amy, @mike ]
    sign_in_as identities(:mike)

    patch agent_keepers_path(@agent), params: { keepers: { user_ids: [ @mike.id ] } }

    assert_response :not_found
    assert_equal [ @amy, @mike ], @agent.keepers.reload
  end

  test "the page names the keepers and says whose account the tools use, and a keeper's view of the page leaves them out" do
    agent = @mike.agents.create!(name: "Tickets", instructions: "Open ticket", model: "fake:fake-model")
    mike_tools = connect_fake_tools(@mike)
    agent.update!(connection_ids: [ mike_tools.id ])
    agent.keep_by [ @amy, @mike ]

    get agent_path(agent)
    assert_select "#keepers", count: 0
    assert_select "#runs"

    sign_in_as identities(:mike)
    get agent_path(agent)
    assert_select "#keepers_title", "Approvers"
    assert_select "#keepers li", /Amy Young/
    assert_select "#keepers li", /Mike Davis/
    assert_select "#agent_card_uses li", /#{mike_tools.display_name}/
    assert_select "#agent_card_uses .agent-facts__note", "Uses Mike Davis’s account and asks its approvers before making changes."
    assert_select "#keepers button", text: "Change"
  end

  test "the approvers dialog lists the chosen people first, each group by name, under a search that has focus when it opens" do
    @agent.keep_by [ @mike ]

    get agent_path(@agent)

    chosen, others = @agent.possible_keepers.partition { it == @mike }
    assert_equal (chosen + others).map(&:name), css_select("#keepers dialog fieldset label").map { it.text.delete_suffix(" · you") }
    assert_select "#keepers dialog input#keepers_search[type=search][autofocus]:not([name])"
  end

    test "with changes off for the account, connections only read" do
    @agent.update!(connection_ids: [ connect_fake_tools(@amy).id ])
    accounts(:acme).update!(changes_disabled: true)

    get agent_path(@agent)

    assert_select "#agent_card_uses .agent-facts__note", "Uses Amy Young’s account and only reads."
    assert_select "#keepers button", "Change"
  end

  test "a keeper sees the agent's page and its runs, a teammate who isn't one doesn't" do
    sign_in_as identities(:mike)
    get agent_path(@agent)
    assert_response :not_found

    @agent.keep_by [ @amy, @mike ]
    get agent_path(@agent)
    assert_response :success
    assert_select "#runs"
    assert_select "form[action=?]", agent_runs_path(@agent), count: 0
  end
end
