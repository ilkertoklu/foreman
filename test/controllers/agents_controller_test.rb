require "test_helper"

class AgentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "index lists the agents by state, each with its last run and what starts it" do
    get agents_path

    assert_response :success
    assert_select "a.btn[href=?]", agents_recipes_path, text: "New agent"
    assert_select ".lists__item[aria-current=page]", "All agents"
    assert_select ".agents__state", "Ready"
    assert_select "a.agent-row[href=?]", agent_path(agents(:daily_summary)) do
      assert_select ".agent-row__name", "Daily support summary"
      assert_select ".agent-row__credit", "Every weekday at 09:00 · hasn’t run yet"
    end
    assert_select ".recipe-card, .recipe-category__pick", count: 0
  end

  test "a paused agent is listed under its own heading" do
    agents(:daily_summary).create_pause!(creator: users(:amy_acme))

    get agents_path

    assert_select "#agents_paused", "Paused"
    assert_select "section:has(#agents_paused) .agent-row__name", "Daily support summary"
  end

  test "an agent's search finds it by name or instructions, and filters the rows as you type" do
    get agents_path(q: "support")
    assert_select ".agent-row__name", "Daily support summary"

    get agents_path(q: "tickets")
    assert_select ".agent-row__name", "Daily support summary"
    assert_select "main[data-controller=list-filter] a.agent-row[data-terms=?]", "Daily support summary Summarize the open support tickets."

    get agents_path(q: "shipping")
    assert_select ".agent-row", count: 0
    assert_select ".agents__none", "No agents match “shipping”."
  end

  test "an agent's search reads a straight apostrophe and a typographic one alike" do
    agents(:daily_summary).update!(name: "Jira’s new issues")

    [ "Jira's", "Jira’s" ].each do |query|
      get agents_path(q: query)
      assert_select ".agent-row__name", "Jira’s new issues"
    end
  end

  test "the list offers all agents first, then your own" do
    get agents_path(list: "mine")

    assert_equal [ agents_path, agents_path(list: "mine") ], css_select(".lists__item").map { it["href"] }
    assert_select ".lists__item[aria-current=page]", "My agents"
    assert_select "input[type=hidden][name=list][value=mine]"
  end

  test "with no agents the list says what they do and leads to the recipes" do
    Agent.where(creator: users(:amy_acme)).destroy_all
    get agents_path(list: "mine")

    assert_select ".agents__empty", /You haven’t set up an agent yet/
    assert_select ".agents__empty a[href=?]", agents_recipes_path, text: "Set up your first agent"
  end

  test "create from the form" do
    assert_difference -> { Agent.count }, 1 do
      post agents_path, params: { agent: { name: "Summary", instructions: "Summarize", trigger: "schedule", frequency: "daily", time_of_day: "07:45", model: "fake:fake-model" } }
    end
    agent = Agent.last
    assert_redirected_to agent_path(agent)
    assert_equal "45 7 * * *", agent.schedule
  end

  test "the form asks when the agent should tell you, when it needs you unless you choose otherwise, and only a new agent can be tried from it" do
    get new_agent_path
    assert_select "fieldset legend", "Let me know"
    assert_equal %w[ every_run when_needed never ], css_select("input[name='agent[notify]']").map { it["value"] }
    assert_select "input[name='agent[notify]'][value=when_needed][checked]"
    assert_select "#agent_try"

    agent = agents(:daily_summary)
    patch agent_path(agent), params: { agent: { notify: "never" } }
    assert agent.reload.notifies_never?

    get edit_agent_path(agent)
    assert_select "input[name='agent[notify]'][value=never][checked]"
    assert_select "#agent_try", count: 0

    get agent_path(agent)
    assert_select "#agent_card_result", /Doesn’t notify you/
  end

  test "a monthly agent at two times, and one every few minutes" do
    post agents_path, params: { agent: { name: "Month start", instructions: "Summarize", trigger: "schedule", frequency: "monthly", day_of_month: "3",
      time_of_day: "09:00, 17:30", model: "fake:fake-model" } }
    follow_redirect!
    assert_select "#agent_card_when dd", text: /On day 3 of every month at 09:00 and 17:30/

    post agents_path, params: { agent: { name: "Queue", instructions: "Look", trigger: "schedule", frequency: "minutes", interval_minutes: "20",
      time_of_day: "", model: "fake:fake-model" } }
    assert_equal "*/20 * * * *", Agent.last.schedule

    post agents_path, params: { agent: { name: "Broken", instructions: "Look", trigger: "schedule", frequency: "daily", time_of_day: "morning", model: "fake:fake-model" } }
    assert_response :unprocessable_content
    assert_select ".field__error", /HH:MM/
  end

  test "a stopped run says so on its card" do
    run = agents(:daily_summary).run_later
    Chat.find(run.id).cancel
    respond(run)

    get agent_path(agents(:daily_summary))

    assert_select "#chat_#{run.id} .agent-status", "Stopped"
    assert_select "#chat_#{run.id} .run-card__outcome", count: 0
  end

  test "without billing, a run card doesn't say what the run cost" do
    agent = agents(:daily_summary)
    run = agent.run_later.tap { respond(it) }
    CreditCharge.create!(account: agent.account, chat: run, amount: 1.5)

    without_billing { get agent_path(agent) }

    assert_select "#chat_#{run.id}"
    assert_select ".run-card__footer", count: 0
  end

  test "each run is a card that opens its chat, reads what it did before what it asks, and links a waiting decision to where it's made" do
    connection = connect_fake_tools(users(:amy_acme))
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connection.id ], trigger: :watch, watch_connection: connection, watch_tool: "search_documents")
    run = agent.run_later(trigger: :watch, input: "New support ticket")
    stub_replies tool_call(:fake_tools_search_documents, query: "invoice"),
      tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"),
      "OK."
    respond(run)
    CreditCharge.create!(account: agent.account, chat: run, amount: 1.5)

    get agent_path(agent)

    assert_select "turbo-cable-stream-source[channel=AgentRunsChannel]"
    assert_select "#chat_#{run.id}" do
      assert_select "a.run-card__link[href=?]", chat_path(run)
      assert_equal [ "On its own", "Your call" ], css_select(".run-stage__title").map { it.text.squish }
      assert_select ".run-card__trigger", /Fake Tools · new item/
      assert_select ".run-stage:nth-child(1) .run-stage__step--done", /Fake Tools\s*·\s*1 search/
      assert_select ".run-stage--current[aria-current=step]:nth-child(2) .run-stage__step--waiting", /Fake Tools · Open ticket · waiting/
      assert_select ".run-stage:nth-child(2) a[href=?]", decisions_path
      assert_select ".agent-status--awaiting", "Waiting for you"
      assert_select ".run-card__footer", "This run used 1.5 credits"
    end
    assert_select "#chat_#{run.id} .mark", count: 0
    assert_select ".agent-sheet__state .mark", "Waiting for your decision"
    assert_select ".run-list .empty"
  end

  test "a waiting run reads Waiting for you and Your call to its approvers, and Waiting for approval and Asks first to a creator who stepped back" do
    mike = users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update_approvers [ mike ]
    agent.update!(connection_ids: [ connect_fake_tools(users(:amy_acme)).id ])
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "OK."
    run = agent.run_later.tap { respond(it) }

    get agent_path(agent)
    assert_select "#chat_#{run.id} .agent-status:not(.agent-status--awaiting)", "Waiting for approval"
    assert_select "#chat_#{run.id} .run-stage:nth-child(2) .run-stage__title", "Asks first"

    sign_in_as identities(:mike)
    get agent_path(agent)
    assert_select "turbo-cable-stream-source[signed-stream-name=?]", Turbo::StreamsChannel.signed_stream_name([ agent, :runs, mike ])
    assert_select "#chat_#{run.id} .agent-status--awaiting", "Waiting for you"
    assert_select "#chat_#{run.id} .run-stage:nth-child(2) .run-stage__title", "Your call"
  end

  test "more runs waiting on an agent's page cost no more queries" do
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connect_fake_tools(users(:amy_acme)).id ])
    wait = -> { stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "OK."; agent.run_later.tap { respond(it) } }
    wait.call
    queries = -> { queries_during { get agent_path(agent) } }
    queries.call
    before = queries.call

    2.times { wait.call }

    after = queries.call
    assert_select ".run-card .agent-status--awaiting", 3
    assert_select ".run-stage__title", text: "Your call", count: 3
    assert_equal before, after
  end

  test "a webhook agent's address is a fact on its page, with a way to renew it" do
    get agent_path(agents(:github_triage))
    assert_select "#agent_webhook_address", agent_webhook_url(agents(:github_triage).token, script_name: "")
    assert_select "form[action=?] button", agent_token_path(agents(:github_triage)), "Renew addresses"

    get edit_agent_path(agents(:github_triage))
    assert_select "#agent_webhook_address", count: 0
  end

  test "a rehearsal runs from the agent's menu" do
    get agent_path(agents(:github_triage))
    assert_select "#agent-menu form[action=?] input[name='run[rehearsal]'][value='1']", agent_runs_path(agents(:github_triage))

    post agent_runs_path(agents(:github_triage)), params: { run: { rehearsal: "1" } }
    assert agents(:github_triage).runs.first.rehearsal?
  end

  test "an agent that hasn't run yet says what starts it" do
    get agent_path(agents(:github_triage))

    assert_select ".run-list .empty" do
      assert_select ".empty__title", "Hasn’t run yet"
      assert_select ".empty__description", "Runs when a request reaches the agent’s address."
    end
    assert_select ".agent-sheet__state", "Hasn’t run yet"
  end

  test "an agent that hasn't run yet also names the addresses it listens on" do
    agents(:github_triage).update!(trigger: "manual", accepts_addresses: true)
    get agent_path(agents(:github_triage))
    assert_select ".empty__description", "Runs when you ask. It also runs on emails and requests to its email and webhook addresses."

    agents(:github_triage).update!(trigger: "email")
    get agent_path(agents(:github_triage))
    assert_select ".empty__description", "Runs when an email reaches the agent’s address. It also runs on requests to its webhook address."
  end

  test "a scheduled agent that hasn't run yet says when it runs next" do
    agent = agents(:daily_summary)

    get agent_path(agent)

    assert_select ".run-list .empty__description", /\ANext run #{Regexp.escape I18n.l(agent.next_run_at, format: :short)}\./
  end

  test "a watching agent that hasn't run yet says what it waits for, not when it next looks" do
    agent = agents(:github_triage)
    inbox = FakeMCP.new.tool("search_threads", "Searches email in Gmail.", { query: :string, pageSize: :integer }, read_only: true) { "[]" }
    register_fake_integration :gmail, name: "Gmail", description: "Test", oauth: false, token: true, server: inbox
    users(:amy_acme).connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)
    agent.update!(trigger: :watch, watch_preset: "gmail")

    get agent_path(agent)

    assert_select ".run-list .empty__description", /\ARuns when a new email arrives in Gmail\./
    assert_select ".agent-sheet__state", "Hasn’t run yet"
  end

  test "an agent that also takes e-mail and webhooks lists every way it starts under When" do
    agent = agents(:github_triage)
    connect_fake_gitlab(users(:amy_acme))
    agent.update!(trigger: :watch, watch_preset: "gitlab_mr", watch_preset_inputs: { "gitlab_project" => FakeMCP::Gitlab::PROJECT }, accepts_addresses: true)

    get agent_path(agent)

    assert_equal [ "When a new merge request is opened in GitLab", "When an email reaches the agent’s address", "When a request reaches the agent’s address" ],
      css_select("#agent_card_when li").map { it.text.squish }
  end

  test "an agent started only by its watch lists the watch alone under When" do
    agent = agents(:github_triage)
    connect_fake_gitlab(users(:amy_acme))
    agent.update!(trigger: :watch, watch_preset: "gitlab_mr", watch_preset_inputs: { "gitlab_project" => FakeMCP::Gitlab::PROJECT })

    get agent_path(agent)

    assert_equal [ "When a new merge request is opened in GitLab" ], css_select("#agent_card_when li").map { it.text.squish }
  end

  test "a paused agent that hasn't run yet says it waits to be resumed" do
    post agent_pause_path(agents(:github_triage))

    get agent_path(agents(:github_triage))

    assert_select ".run-list .empty__description", /\APaused\. It starts running once you resume it\./
    assert_select ".agent-sheet__title .agent-face--paused"
  end

  test "pause and resume" do
    post agent_pause_path(agents(:daily_summary))
    assert agents(:daily_summary).reload.paused?
    assert_equal users(:amy_acme), agents(:daily_summary).pause.creator

    get agent_path(agents(:daily_summary))
    assert_select ".agent-sheet__state", "Paused"
    assert_select ".sheet__actions form[action=?] input[name=_method][value=delete]", agent_pause_path(agents(:daily_summary))
    assert_select ".sheet__actions button", "Resume"

    post agent_pause_path(agents(:daily_summary))
    assert_redirected_to agent_path(agents(:daily_summary))

    delete agent_pause_path(agents(:daily_summary))
    assert_not agents(:daily_summary).reload.paused?
  end

  test "resuming an agent that no longer holds together keeps it paused and says what to fix" do
    agents(:daily_summary).update_columns(trigger: "outlook", schedule: nil)
    post agent_pause_path(agents(:daily_summary))

    delete agent_pause_path(agents(:daily_summary))

    assert_redirected_to agent_path(agents(:daily_summary))
    assert_equal "Daily support summary can’t run again until you fix this: Trigger needs Microsoft 365 connected first on the Connections page.", flash[:alert]
    assert agents(:daily_summary).reload.paused?
  end

  test "an agent's older runs are a page away" do
    agent = agents(:daily_summary)
    (Paginated::PER_PAGE + 1).times { |n| agent.runs.create!(account: agent.account, creator: agent.creator, trigger: "manual", model: "fake-model", provider: "fake", created_at: n.minutes.ago) }

    get agent_path(agent)
    assert_select "a[href=?]", agent_path(agent, page: 2), text: "Older runs"

    get agent_path(agent, page: 2)
    assert_select ".run-card", count: 1
  end

  test "a leaked address can be replaced" do
    agent = agents(:github_triage)
    old_token = agent.token

    patch agent_token_path(agent)

    assert_redirected_to agent_path(agent)
    assert_not_equal old_token, agent.reload.token
    post agent_webhook_path(old_token)
    assert_response :not_found
  end

  test "an agent's facts are one group a screen reader names after the agent" do
    get agent_path(agents(:daily_summary))

    assert_select "dl#agent_card[role=group][aria-label=?]", "About Daily support summary"
  end

    test "agents are private to their creator" do
    sign_in_as identities(:mike)

    get agent_path(agents(:daily_summary))
    assert_response :not_found
    post agent_runs_path(agents(:daily_summary))
    assert_response :not_found
  end

  test "agent runs stay out of the jump panel's chats, chats with an agent don't" do
    agents(:github_triage).run_later
    agents(:github_triage).start_conversation("Suggest labels", by: users(:amy_acme))

    get new_chat_path
    assert_select "nav[aria-labelledby=jump_panel_recent] .jump-panel__item", count: 1, text: "Suggest labels"
  end

  test "the agent's form says changes wait for its approvers in Decisions" do
    get edit_agent_path(agents(:daily_summary))
    assert_select "#agent_does_title", "Does"
    assert_select "label[for=agent_instructions]", "Instructions"
    assert_select ".agent-form__fact", /The agent asks first: anything it would change in a tool waits for your approval in Decisions./
  end

  test "the agent's page shows a placeholder in its instructions as written" do
    agents(:daily_summary).update!(instructions: %(Write "Development started: <GitLab issue link>" in Jira.\n\n<img src="https://dis.example/p.png">))

    get agent_path(agents(:daily_summary))
    assert_select ".agent-facts__instructions", %(Write "Development started: <GitLab issue link>" in Jira. <img src="https://dis.example/p.png">)
    assert_select ".agent-facts__instructions img", count: 0
  end

  test "long instructions are drawn folded with their toggle, short ones open without it, so the page never folds after it appears" do
    agents(:daily_summary).update!(instructions: "Read the new tickets in the support queue, sort them by topic, and write a short summary of each.\n" * 12)
    get agent_path(agents(:daily_summary))
    assert_select ".fold.fold--folded"
    assert_select ".fold__toggle:not([hidden])"

    agents(:daily_summary).update!(instructions: "Sum up the open tickets every morning.")
    get agent_path(agents(:daily_summary))
    assert_select ".fold:not(.fold--folded)"
    assert_select ".fold__toggle[hidden]"
  end

  test "the agent's box sent empty runs it for its creator, and asks a teammate for a message" do
    agent = agents(:github_triage)
    agent.update!(project: projects(:budget))

    get agent_path(agent)
    assert_select "form.composer[action=?] button.composer__send--run[formaction=?]", agent_chats_path(agent), agent_runs_path(agent)

    sign_in_as identities(:mike)
    get agent_path(agent)
    assert_select "button.composer__send--run", count: 0
    assert_no_difference -> { Chat.count } do
      post agent_chats_path(agent), params: { chat: { content: "" } }
    end
    assert_response :unprocessable_content
    assert_select ".composer__error", /Write a message first/
  end

  test "runs are filtered to the running, the waiting, the ones you decided on and the failed" do
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connect_fake_tools(users(:amy_acme)).id ])
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "OK."
    waiting = agent.run_later.tap { respond(it) }
    failed = agent.run_later.tap { it.update!(status: :failed) }
    finished = agent.run_later.tap { it.update!(status: :idle) }

    get agent_path(agent)
    assert_equal [ "All", "Running", "Waiting", "Decided by you", "Failed" ], css_select("#agent_runs .lists__item").map { it.text.squish }
    assert_select "#agent_runs .lists__item[aria-current=page]", "All"
    assert_select ".run-card", count: 3

    get agent_path(agent, filter: "waiting")
    assert_select ".run-card", count: 1
    assert_select "#chat_#{waiting.id}"
    assert_select "#agent_runs .lists__item[aria-current=page]", "Waiting"
    assert_select "turbo-cable-stream-source[channel=AgentRunsChannel]", count: 0

    get agent_path(agent, filter: "failed")
    assert_select ".run-card", count: 1
    assert_select "#chat_#{failed.id}"

    get agent_path(agent, filter: "yours")
    assert_select ".run-card", count: 0
    assert_select ".empty__title", "You haven’t decided on any runs"

    waiting.decide(waiting.undecided_tool_calls.first, approved: false, by: users(:amy_acme))
    get agent_path(agent, filter: "yours")
    assert_select ".run-card", count: 1
    assert_select "#chat_#{waiting.id}"
    assert_select "#chat_#{finished.id}", count: 0
  end

  test "the card says which other instructions the agent follows" do
    agent = agents(:daily_summary)
    get agent_path(agent)
    assert_select "#agent_card_does .agent-facts__note", count: 0

    accounts(:acme).update!(instructions: "Write formally.")
    users(:amy_acme).update!(instructions: "Keep it short.")
    get agent_path(agent)
    assert_select "#agent_card_does .agent-facts__note", "It also follows your and Acme’s instructions."
  end

  test "the agent page's chat box has the web switch, and the chat keeps it" do
    get agent_path(agents(:daily_summary))
    assert_select "input[name='chat[web_search]']", count: 0

    accounts(:acme).update!(web_search_enabled: true)
    get agent_path(agents(:daily_summary))
    assert_select "form.composer label.composer__web", text: /1 credit per search/
    assert_select "input[name='chat[web_search]'][type=checkbox]:not([checked])"

    post agent_chats_path(agents(:daily_summary)), params: { chat: { content: "What’s the dollar rate today?", web_search: "1" } }
    assert Chat.last.web_search?
  end

  test "an agent searches the web only once it's set to, which the form offers when the account allows it" do
    get edit_agent_path(agents(:daily_summary))
    assert_select "input[name='agent[web_search]']", count: 0

    accounts(:acme).update!(web_search_enabled: true)
    get edit_agent_path(agents(:daily_summary))
    assert_select "input[name='agent[web_search]'][type=checkbox]:not([checked])"

    patch agent_path(agents(:daily_summary)), params: { agent: { web_search: "1" } }
    assert agents(:daily_summary).reload.web_search?
  end

  test "an agent is its creator's alone until its page moves it into a project" do
    agent = agents(:daily_summary)

    get agent_path(agent)
    assert_select "#agent_card_seen", /Only you/
    assert_select "#agent_card_seen form[action=?] select[name='agent[project_id]'] option[selected]", agent_path(agent), count: 0

    patch agent_path(agent), params: { agent: { project_id: projects(:budget).id } }
    assert_equal projects(:budget), agent.reload.project

    get agent_path(agent)
    assert_select "#agent_card_seen a[href=?]", project_path(projects(:budget)), projects(:budget).name
    assert_select "#agent_card_seen select[name='agent[project_id]'] option[selected][value=?]", projects(:budget).id.to_s
  end

  test "the agent's own menu pins it first, for a teammate in its project too, who gets nothing else there" do
    agent = agents(:github_triage)
    agent.update!(project: projects(:budget))

    get agent_path(agent)
    assert_select "#agent-menu > form:first-child[action=?] button", agent_pin_path(agent), text: "Pin"

    sign_in_as identities(:mike)
    get agent_path(agent)
    assert_select "#agent-menu .menu__item", count: 1
    assert_select "#agent-menu form[action=?] button", agent_pin_path(agent), text: "Pin"

    post agent_pin_path(agent)
    assert_redirected_to agent_path(agent)
    follow_redirect!
    assert_select "#agent-menu form[action=?] input[name=_method][value=delete]", agent_pin_path(agent)
    assert_select "#agent-menu button", text: "Unpin"
  end

  test "an agent whose last run failed says so in its row and its header, and leads to that run" do
    agent = agents(:daily_summary)
    run = agent.run_later.tap { it.update!(status: :failed) }

    get agents_path
    assert_select "a.agent-row[href=?]", agent_path(agent, anchor: dom_id(run)) do
      assert_select ".agent-face--failed"
      assert_select ".agent-row__credit .agent-row__failed", /failed .+ ago\z/
    end

    get agent_path(agent)
    assert_select ".agent-sheet__title .agent-face--failed"
    assert_select ".agent-sheet__failed", /\AIts last run failed .+ ago\.\z/
    assert_select ".agent-sheet__state a[href=?]", agent_path(agent, anchor: dom_id(run)), "See why"
    assert_select "##{dom_id(run)}.run-card--failed"
  end

  test "a refused agent names the field by its label and leaves focus to the first field to fix" do
    post agents_path, params: { agent: { name: "Empty", instructions: "", trigger_choice: "manual" } }

    assert_response :unprocessable_content
    assert_select "#agent_instructions[aria-invalid=true]"
    assert_select ".field__error", "Instructions can’t be blank"
    assert_select "#agent_draft_composer textarea[autofocus]", count: 0
  end

  test "an agent can't go into a project its creator doesn't see" do
    hidden = users(:amy_acme).projects.create!(name: "Hidden", all_access: false)
    sign_in_as identities(:mike)
    post agents_path, params: { agent: { name: "Budget", instructions: "Summarize.", project_id: hidden.id } }

    assert_response :unprocessable_content
    assert_not Agent.exists?(name: "Budget")
  end

  test "teammates chat with an agent in their project and read its runs, but can't change it or see its approvers and address" do
    agent = agents(:github_triage)
    agent.update!(project: projects(:budget))
    run = agent.run_later
    sign_in_as identities(:mike)

    get agents_path
    assert_select "a.agent-row[href=?]", agent_path(agent)
    get agents_path(list: "mine")
    assert_select "a.agent-row[href=?]", agent_path(agent), count: 0

    get agent_path(agent)
    assert_response :success
    assert_select "form[action='#{agent_chats_path(agent)}']"
    assert_select ".agent-facts__change", count: 0
    assert_select "#runs_title", "Runs"
    assert_select "a[href='#{chat_path(run)}']"
    assert_select "turbo-cable-stream-source[channel=AgentRunsChannel]", 1
    assert_select "#approvers", count: 0
    assert_select "#agent_webhook_address", count: 0

    get chat_path(run)
    assert_response :success
    assert_select ".badge", "Read-only"
    assert_select "#composer", count: 0
    get agent_path(agent)
    assert_select "a[href='#{edit_agent_path(agent)}']", count: 0

    post agent_chats_path(agent), params: { chat: { content: "What is this issue?" } }
    assert_equal users(:mike_acme), Chat.last.creator

    get edit_agent_path(agent)
    assert_response :not_found
    post agent_runs_path(agent)
    assert_response :not_found
  end

  test "an agent works from a project of this account only" do
    agent = agents(:daily_summary)

    patch agent_path(agent), params: { agent: { project_id: projects(:budget).id } }
    assert_redirected_to agent_path(agent)
    assert_equal projects(:budget), agent.reload.project

    get agent_path(agent)
    assert_select "a[href=?]", project_path(projects(:budget)), text: "2026 budget"

    other = accounts(:globex).projects.create!(name: "Other", creator: users(:zoe_globex))
    patch agent_path(agent), params: { agent: { project_id: other.id } }
    assert_response :unprocessable_content
    assert_equal projects(:budget), agent.reload.project
  end

  test "an unknown trigger is a validation error, not a crash" do
    assert_no_difference -> { Agent.count } do
      post agents_path, params: { agent: { name: "Summary", instructions: "Summarize", trigger: "always" } }
    end
    assert_response :unprocessable_content
  end
  test "the agent form offers to fill itself from a description, a recipe's card doesn't" do
    get new_agent_path
    assert_select "#agent_draft textarea[name='draft[description]']"

    get new_agents_recipe_setup_path("weekly_pipeline_review")
    assert_select "#agent_draft", count: 0
  end

  test "without billing, the agent form and a recipe's card name no credits" do
    accounts(:acme).update!(web_search_enabled: true)

    without_billing { get new_agent_path }
    assert_select "input[name='agent[web_search]']"
    assert_select "main", text: /credit|per answer|per search/i, count: 0

    without_billing { get new_agents_recipe_setup_path("weekly_pipeline_review") }
    assert_select ".agent-recipe__cost", count: 0
    assert_select "main", text: /credit|per answer|per search/i, count: 0
  end

  test "a broken tool says so and leads to reconnecting it, like Connections does" do
    users(:amy_acme).connections.create!(integration_key: "github", access_token: "secret", status: :connected, broken_at: Time.current)
    get new_agent_path

    assert_select ".agent-uses__tool", text: /GitHub.·\sDisconnected/ do
      assert_select "a[href=?]", connections_path(anchor: "integration_github"), "Reconnect"
    end
    assert_select ".agent-uses__more", text: /GitLab/ do
      assert_select "button[aria-haspopup=dialog]", "Connect a tool"
    end
    assert_select ".agent-uses__more", text: /GitHub/, count: 0
  end

  test "a tool whose connection broke stays chosen in the agent's form, says so, and saving the form keeps it" do
    agent = agents(:daily_summary)
    broken = users(:amy_acme).connections.create!(integration_key: "github", access_token: "secret", status: :connected, broken_at: Time.current)
    agent.update!(connections: [ broken ])

    get edit_agent_path(agent)
    assert_select "input[type=checkbox][name='agent[connection_ids][]'][value=?][checked]", broken.id.to_s
    sent = css_select("input[name='agent[connection_ids][]']").select { it["type"] == "hidden" || it["checked"] }.map { it["value"] }

    patch agent_path(agent), params: { agent: { connection_ids: sent } }
    assert_equal [ broken ], agent.reload.connections
  end

  test "the last section names web search only where the account offers it" do
    accounts(:acme).update!(web_search_enabled: true)
    get new_agent_path

    assert_select "#agent_changes_title", "Changes and web search"
    assert_select "input[type=checkbox][name='agent[web_search]']"
  end

  test "the blank form asks its name and who sees it, then when, what it uses, what it does, where the result goes and what it may change" do
    get new_agent_path
    assert_select "form#agent_form[action=?]", agents_path
    assert_select "#agent_try[formaction=?]", agents_trials_path

    assert_equal [ "Name", "Who sees it" ], css_select(".agent-form__basics .label").map { it.text.squish }
    assert_equal [ "When", "Uses", "Does", "Result", "Changes" ], css_select(".agent-form__heading").map(&:text)
    assert_select "input[name='agent[trigger_choice]'][checked]", count: 0
    Agent::TRIGGER_CHOICES.each_key { assert_select "input[name='agent[trigger_choice]'][value=?]", it }
    assert_select ".agent-when__panel--schedule select[name='agent[frequency]']"
    assert_select ".agent-when__panel--schedule select[name='agent[model]']", count: 0
    assert_select "#agent_draft textarea[name='draft[description]']"
  end

  test "an agent with a run waiting for my approval is listed first, as waiting on me" do
    agents(:daily_summary).update!(connection_ids: [ connect_fake_tools(users(:amy_acme)).id ])
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    run = agents(:daily_summary).run_later.tap { respond(it) }

    get agents_path

    assert_select ".agents__group:first-child .agents__state .mark", "Waiting for you"
    assert_select "section:has(#agents_waiting) .agent-row__name", "Daily support summary"
    assert_select "#agents_waiting + .agents__rows .agent-face--expecting"

    run.decide run.undecided_tool_calls.sole, approved: false
    run.update!(status: :idle)
    get agents_path
    assert_select "#agents_waiting", count: 0
  end

  test "picking a connection lists only its tools that read" do
    connect_fake_tools_to_watch
    get new_agent_path
    assert_select "input[name='agent[trigger_choice]'][value=watch]"
    assert_select ".agent-when__panel--watch select[name='agent[watch_connection_id]'] option[value=?]", @connection.id.to_s

    get connection_read_tools_path(@connection, selected: "list_tickets")
    assert_select "turbo-frame#watch_tools select[name='agent[watch_tool]']" do
      assert_select "option[value=list_tickets][selected]"
      assert_select "option[value=search_documents]"
      assert_select "option[value=create_ticket]", count: 0
      assert_select "option[value=delete_ticket]", count: 0
    end
  end

  test "an agent watching a tool says what it watches" do
    connect_fake_tools_to_watch
    post agents_path, params: { agent: { name: "Tickets", instructions: "Reply", trigger: "watch",
      watch_connection_id: @connection.id, watch_tool: "list_tickets", watch_arguments_json: %({ "status": "open" }) } }
    agent = users(:amy_acme).agents.find_by!(name: "Tickets")
    assert_redirected_to agent_path(agent)

    get agent_path(agent)
    assert_select "#agent_card", /When List tickets shows something new in Fake Tools/

    get edit_agent_path(agent)
    assert_select "turbo-frame#watch_tools[src*=?]", "read_tools"
    assert_select "textarea[name='agent[watch_arguments_json]']", /"status": "open"/
  end

  test "a recipe starts a preset watch, and the preset's inputs set it up" do
    connect_fake_tools_to_watch
    get new_agents_recipe_agent_path("jira_issue_triage")
    assert_select "input[name='agent[trigger_choice]'][value=jira][checked]"
    assert_select ".agent-when__panel--jira input[name='agent[watch_preset_inputs][jira_site]']"
    assert_select ".agent-when__panel--jira .field__hint", /connect Jira and Confluence/

    server = FakeMCP.new.tool("search_files", "Files", { query: :string, pageSize: :integer }, read_only: true) { "[]" }
    register_fake_integration :google_drive, name: "Google Drive", description: "Test", oauth: false, token: true, server: server
    users(:amy_acme).connections.create!(integration_key: "google_drive", access_token: "secret", status: :connected)

    post agents_path, params: { agent: { name: "Contracts", instructions: "Summarize", trigger_choice: "google_drive",
      watch_connection_id: "", watch_arguments_json: "", watch_preset_inputs: { drive_folder: "https://drive.google.com/drive/folders/1AbC" } } }
    agent = users(:amy_acme).agents.find_by!(name: "Contracts")
    assert_redirected_to agent_path(agent)
    assert_equal({ "query" => "parentId = '1AbC'", "pageSize" => 25 }, agent.watch_arguments)

    get agent_path(agent)
    assert_select "#agent_card", /When a file is added to a Drive folder/
  end

  test "the form offers Outlook and Teams triggers with the person's channels, and the agent says what it watches" do
    connect_microsoft_with_a_teams_channel
    get new_agent_path
    assert_select "input[name='agent[trigger_choice]'][value=outlook]"
    assert_select "select[name='agent[watch_channel]'] option[value=?]", "T1|C1|Sales › General", "Sales › General"

    post agents_path, params: { agent: { name: "Channel watch", instructions: "Reply", trigger: "teams", watch_channel: "T1|C1|Sales › General", watch_query: "urgent" } }
    agent = users(:amy_acme).agents.find_by!(name: "Channel watch")
    assert_redirected_to agent_path(agent)

    get agent_path(agent)
    assert_select "#agent_card", /When someone posts in the Sales › General channel in Teams \(urgent\)/
  end

  test "an owner starts a new agent that answers in Teams, and it has to be shared in a project" do
    connect_microsoft_with_a_teams_channel
    place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    get new_agent_path(answer_in_teams: 1)
    assert_select "input[type=checkbox][name=answer_in_teams][checked]"
    assert_select "label", /Answer in Teams · Acme Inc. channels/

    assert_no_difference -> { Agent.count } do
      post agents_path, params: { answer_in_teams: "1", agent: { name: "Teams responder", instructions: "Answer questions." } }
    end
    assert_response :unprocessable_content
    assert_select "input[type=checkbox][name=answer_in_teams][checked]"
    assert_select "form[action=?]", agents_path
    assert_nil place.reload.agent

    post agents_path, params: { answer_in_teams: "1", agent: { name: "Teams responder", instructions: "Answer questions.", project_id: projects(:budget).id } }
    assert_equal users(:amy_acme).agents.find_by!(name: "Teams responder"), place.reload.agent
  end

  test "Teams answering is switched from the agent's menu once it exists, not from its form" do
    connect_microsoft_with_a_teams_channel
    accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    get edit_agent_path(agents(:daily_summary))
    assert_select "input[name=answer_in_teams]", count: 0
  end

  test "a member's new agent form doesn't offer Teams" do
    connect_microsoft_with_a_teams_channel
    accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")
    sign_in_as identities(:mike)

    get new_agent_path(answer_in_teams: 1)
    assert_select "input[name=answer_in_teams]", count: 0

    post agents_path, params: { answer_in_teams: "1", agent: { name: "Teams responder", instructions: "Answer questions.", project_id: projects(:budget).id } }
    assert users(:mike_acme).agents.exists?(name: "Teams responder")
    assert_nil accounts(:acme).teams_place.agent
  end

  test "results go by email or stay here; Teams and WhatsApp are not destinations" do
    connect_microsoft_with_a_teams_channel
    get new_agent_path
    assert_select "input[name='agent[delivery]']", 2
    assert_select "input[name='agent[delivery]'][value=email]"
    assert_select "input[name='agent[delivery]'][value=none]"
    assert_select "select[name='agent[delivery_channel]'], select[name='agent[delivery_chat]']", count: 0

    post agents_path, params: { agent: { name: "Daily summary", instructions: "Summarize", delivery: "teams_chat" } }
    assert_response :unprocessable_content
    assert_not users(:amy_acme).agents.exists?(name: "Daily summary")
  end

  test "what a shared agent's run waits on is put to its approvers alone" do
    within_account accounts(:globex)
    agents(:support_tickets).update!(project: projects(:globex_hq))

    sign_in_as identities(:zoe)
    get agent_path(agents(:support_tickets))
    assert_no_match "Answer in Decisions", css_select(".agent-sheet__runs").sole.text

    sign_in_as identities(:dana)
    get agent_path(agents(:support_tickets))
    assert_select ".agent-sheet__runs", text: /Answer in Decisions/
  end

  private
    def connect_fake_tools_to_watch
      @connection = connect_fake_tools(users(:amy_acme))
    end

    def connect_microsoft_with_a_teams_channel
      stub_oauth_apps :microsoft
      connect_microsoft users(:amy_acme)
      @stubs.get("https://graph.microsoft.com/v1.0/me/joinedTeams") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "T1", displayName: "Sales" } ] }.to_json ] }
      @stubs.get("https://graph.microsoft.com/v1.0/teams/T1/channels") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "C1", displayName: "General" } ] }.to_json ] }
    end
end
