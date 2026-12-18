require "test_helper"

class DecisionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    @user = users(:dana_globex)
  end

  test "nothing waiting before the first agent says so and offers a new chat, things to ask and recipes instead" do
    sign_in_with_nothing_waiting
    @user.agents.destroy_all
    get decisions_path

    assert_select "title", /\ADecisions ·/
    assert_select "h1", "Decisions"
    assert_select "main", /Nothing is waiting for you\. When a chat or an agent needs you, it shows up here\./
    assert_select "form[action=?] textarea[name='chat[content]']", chats_path
    assert_select "ul[aria-label='Example questions'] li", minimum: 2 do |rows|
      rows.each do |row|
        question = row.at_css("button[type=button][data-action='suggestions#use']")["data-suggestions-text-param"]
        assert_includes row.text.squish, question.delete_suffix(": ")
      end
    end
    assert_select "#recipe_gallery .recipe-card", Agent::RecipeGallery::PICKS_FOR_YOU
    assert_select "#recipe_gallery a.recipe-category__all[data-turbo-frame]", count: 0
    assert_select "#your_agents_title", count: 0
    assert_select ".empty", count: 0
  end

  test "nothing waiting once there are agents lists them to run, and leaves the recipes to a new agent" do
    sign_in_with_nothing_waiting
    get decisions_path

    assert_select ".prompts", count: 0
    assert_select "#your_agents_title", /Your agents\s+#{@user.agents.count}/ do
      assert_select "a[href=?]", agents_path
    end
    assert_select "a#your_agents_new[href=?]", agents_recipes_path, /New agent/
    assert_select ".decisions-agents__row", @user.agents.count
    assert_select ".decisions-agents__row", text: /Daily support summary/ do
      assert_select "a[href=?]", agent_path(agents(:daily_summary))
      assert_select "form[action=?] button", agent_runs_path(agents(:daily_summary)), "Run now"
    end
    assert_select "#recipe_gallery", count: 0
  end

  test "only the first few agents are listed while nothing waits, with how many more there are" do
    sign_in_with_nothing_waiting
    (6 - @user.agents.count).times { @user.agents.create!(name: "Agent #{it}", instructions: "Summarize.", trigger: "manual") }

    get decisions_path

    assert_select ".decisions-agents__row", 5
    assert_select ".decisions-agents__more a[href=?]", agents_path, "1 more agent"
  end

  test "a chat and two agent runs wait in one list, oldest first, with the oldest open" do
    chat, tool_call = chats(:ticket_request), ruby_llm_tool_calls(:ticket_request)

    get decisions_path

    assert_select ".decision-row", 3
    assert_equal [ "Open a ticket for the invoice problem", "Open a support ticket", "Weekly support report" ], css_select(".decision-row__source").map(&:text)
    assert_select ".decision-row[aria-current=true]", /Open a ticket for the invoice problem/
    assert_select ".decision-row", text: /Change/, count: 3
    assert_select "h1", "Decisions"
    assert_select ".decisions__lede", "3 decisions are waiting for you." do
      assert_select "mark", "3 decisions"
    end
    assert_select ".decision__position", /1 \/ 3/
    assert_select ".decision__pager a", text: "Previous", count: 0
    assert_select ".decision__pager [aria-hidden=true]", "Previous"
    assert_select ".decision__pager a[rel=next][aria-keyshortcuts=J][title='Next (J)'][href=?]", decisions_path(selected: @user.pending_decisions.second.id), "Next"
    assert_select "article##{dom_id(tool_call, :decision)}[tabindex='-1']"
    assert_select ".approval__status", "Waiting for your approval · Fake Tools"
    assert_select ".approval__request", "Open ticket: Invoice PDF won’t open"
    assert_select "form[action=?] button[aria-keyshortcuts=A]", chat_tool_call_approval_path(chat, tool_call), /Approve\s+A/
    assert_select "form[action=?] button[aria-keyshortcuts=D]", chat_tool_call_denial_path(chat, tool_call), /Deny\s+D/
    assert_select "button[aria-keyshortcuts=Z]", /Snooze/
    assert_select "a[aria-keyshortcuts=S][href=?]", decisions_path(selected: @user.pending_decisions.second.id)
    assert_select "a[aria-keyshortcuts=O][href=?]", chat_path(chat, anchor: dom_id(tool_call, :decision))
    assert_select "header.bar .decisions-count", /3/
  end

  test "the bar counts decisions next to Decisions, and no longer next to Agents" do
    get new_chat_path

    assert_select "header.bar a[href=?] mark.decisions-count", decisions_path, text: /3/
    assert_select "header.bar a[href=?] .decisions-count", agents_path, count: 0
  end

  test "the second of three steps back and forth, and a snoozed one counts in the lede apart from the waiting ones" do
    first, second, third = ruby_llm_tool_calls(:ticket_request, :support_tickets_run, :weekly_report_run)
    post decision_snooze_path(third)

    get decisions_path(selected: second.id)

    assert_select ".decisions__lede", "2 decisions are waiting for you. 1 snoozed decision will come back when the snooze ends."
    assert_select ".decision__position", /2 \/ 2/
    assert_select ".decision__pager a[rel=prev][aria-keyshortcuts=K][title='Previous (K)'][href=?]", decisions_path(selected: first.id), "Previous"
    assert_select ".decision__pager a", text: "Next", count: 0
    assert_select ".decision__pager [aria-hidden=true]", "Next"
    assert_select ".decision__source", text: /Snoozed/, count: 0
    assert_select ".decisions-queue__view[aria-current=page]", /Now\s+2/
    assert_select ".decisions-queue__view:not([aria-current])", /Snoozed\s+1/

    assert_select "header.bar mark.decisions-count", /\A2/

    get decisions_path(selected: third.id, view: "snoozed")
    assert_select ".decision-row", 1
    assert_select ".decision-row[aria-current=true] .decision-row__note", /Snoozed until/
    assert_select ".decision__source", /Snoozed until \d\d:\d\d/
    assert_select ".decision__position", /1 \/ 1/
    assert_select ".decisions-queue__view:not([aria-current]) .decisions-queue__count--waiting", "2"
    assert_select "header.bar mark.decisions-count", /\A2/
  end

  test "with every decision snoozed, nothing waits now: the bar carries no marker and Now is 0" do
    @user.pending_decisions.each { post decision_snooze_path(it) }

    get decisions_path(view: "snoozed")

    assert_select "header.bar mark.decisions-count", count: 0
    assert_select "header.bar .decisions-count--none", "None waiting"
    assert_select ".decisions-queue__count--waiting", count: 0
  end

  test "a link to a decision opens that decision in the list it is in, whichever list the link names" do
    waiting, put_off = ruby_llm_tool_calls(:ticket_request, :support_tickets_run)
    post decision_snooze_path(put_off)

    get decisions_path(selected: put_off.id)
    assert_redirected_to decisions_path(selected: put_off.id, view: "snoozed")
    follow_redirect!
    assert_select "##{dom_id(put_off, :decision)}"
    assert_select ".decisions-queue__view[aria-current=page]", /Snoozed\s+1/
    assert_select ".decision-row[aria-current=true] .decision-row__note", /Snoozed until/

    get decisions_path(selected: waiting.id, view: "snoozed")
    assert_redirected_to decisions_path(selected: waiting.id)
    follow_redirect!
    assert_select "##{dom_id(waiting, :decision)}"
    assert_select ".decisions-queue__view[aria-current=page]", /Now\s+2/
  end

  test "a list with none says so where the card would be, and points to the other list" do
    get decisions_path(view: "snoozed")
    assert_response :success
    assert_select ".decisions-queue__view[aria-current=page]", /Snoozed\s+0/
    assert_select ".decision", count: 0
    assert_select ".decision-row", count: 0
    assert_select ".decisions__none .empty__title", "You have no snoozed decisions"

    @user.pending_decisions.each { post decision_snooze_path(it) }
    get decisions_path
    assert_response :success
    assert_select ".decisions__lede", "3 snoozed decisions will come back when the snooze ends."
    assert_select ".decisions-queue__view[aria-current=page]", /Now\s+0/
    assert_select ".decision", count: 0
    assert_select ".decisions__none .empty__title", "No decisions are waiting for you right now"
    assert_select ".decisions__none a[href=?]", decisions_path(view: "snoozed"), "open the snoozed list"
  end

  test "approving here does what it does in the chat, then opens the next one" do
    chat, tool_call, following = chats(:ticket_request), ruby_llm_tool_calls(:ticket_request), ruby_llm_tool_calls(:support_tickets_run)
    here = decisions_url(selected: tool_call.id)

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_tool_call_approval_path(chat, tool_call), headers: { "HTTP_REFERER" => here }
    end
    assert_redirected_to here
    assert chat.reload.responding?
    assert_equal "approved", tool_call.reload.approval

    follow_redirect!
    assert_redirected_to decisions_path(selected: following.id)
    follow_redirect!
    assert_select ".decision-row", 2
    assert_select ".decision-row[aria-current=true] .decision-row__source", "Open a support ticket"
    assert_select "##{dom_id(following, :decision)}"
  end

  test "a reasoned denial here reaches the model as it does from the chat" do
    chat, tool_call = chats(:ticket_request), ruby_llm_tool_calls(:ticket_request)

    post chat_tool_call_denial_path(chat, tool_call), params: { reason: "Let’s talk it over with the team first." }, headers: { "HTTP_REFERER" => decisions_url(selected: tool_call.id) }

    assert_redirected_to decisions_url(selected: tool_call.id)
    assert_equal [ "denied", "Let’s talk it over with the team first." ], [ tool_call.reload.approval, Decision.new(tool_call).denial_reason ]
    follow_redirect!
    assert_redirected_to decisions_path(selected: ruby_llm_tool_calls(:support_tickets_run).id)
  end

  test "a proposed agent waits here on its own card" do
    chat = @user.chats.start("Remind me about invoices every Monday", model: ChatModel.default_for(@user))
    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "09:00", connection_ids: [ connections(:dana_fake_tools).id ], delivery: "email"),
      "OK."
    respond(chat)

    get decisions_path(selected: chat.undecided_tool_calls.sole.id)

    assert_select ".decision-row__what", "Set up the “Invoice reminder” agent"
    assert_select ".decision .agent-proposal .approval__request", "Set up the “Invoice reminder” agent, every Monday at 09:00"
    assert_select ".decision .agent-proposal .approval__status", "Waiting for your approval · Agent proposal"
    assert_select ".agent-proposal a:not([aria-keyshortcuts])[href=?]", new_agents_proposal_adoption_path(chat.undecided_tool_calls.sole.id), text: "Edit"
    assert_select ".decision__why .decision__reasons dd", /Setting up an agent is a change that lasts after the chat ends/
  end

  test "a change card offers Shift+A for the rest of the chat and W for why it asks, with the words it asked with" do
    get decisions_path

    assert_select ".approval__allow button[aria-keyshortcuts='Shift+A']", /Allow for this chat: Open ticket\s+⇧A/
    assert_select ".decision__why summary[aria-keyshortcuts=W]", /Why am I being asked\?\s+W/
    assert_select ".decision__reasons dd", /set to “Ask first”/
    assert_select ".decision__reasons dd", /It waits until someone decides/
    assert_select ".decision__reasons dd.prose", "I'm opening a ticket to pass the invoice on to the team."
  end

  test "a draft's card offers its text to edit, with E to reach it" do
    fake_tools.tool("send_message", "Sends an email.", { to: :string, body: :string }, title: "Send email") { "Sent." }
    chat = @user.chats.start("Write to Mark", model: ChatModel.default_for(@user), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_send_message, to: "mark@example.com", body: "Hi Mark"), "OK."
    respond(chat)

    get decisions_path(selected: chat.undecided_tool_calls.sole.id)

    assert_select ".decision .stamp", "Draft"
    assert_select ".decision textarea.approval__editor[aria-keyshortcuts=E]", "Hi Mark"
    assert_select ".decision__keys", /E\s+lets you edit the text/
  end

  test "a teammate's waiting change isn't listed, and can't be decided from here" do
    sign_in_as identities(:zoe)
    theirs, tool_call = chats(:ticket_request), ruby_llm_tool_calls(:ticket_request)

    get decisions_path
    assert_select ".decision-row", 0

    post chat_tool_call_approval_path(theirs, tool_call)
    assert_redirected_to decisions_url
    post chat_tool_call_denial_path(theirs, tool_call)
    assert_redirected_to decisions_url
    post decision_snooze_path(tool_call)
    assert_response :not_found
    assert_equal "pending", tool_call.reload.approval
  end

  test "a question waits beside the changes as a Question, picked by number, and answering it moves on" do
    stub_replies tool_call(:ask_person, question: "Which price should we use?", options: [ { label: "List", then: "" }, { label: "Promotional", then: "" } ], recommended: 0, reason: "It’s in the contract.", answer_by: 1.hour.ago.iso8601),
      "OK."
    chat = @user.chats.start("Prepare a quote", model: ChatModel.default_for(@user)).tap { respond(it) }.reload
    question = chat.undecided_tool_calls.sole

    get decisions_path(selected: question.id)

    assert_select ".decision-row .stamp", text: "Question", count: 1
    assert_select ".decision-row[aria-current=true] .decision-row__what", "Which price should we use?"
    assert_select ".decision-row[aria-current=true] .decision-row__note", /\AWas due .+\z/
    assert_select ".question .approval__state", "A question for you"
    assert_select ".question__deadline--overdue", count: 1
    assert_select "button.question__option[aria-keyshortcuts='1'][data-decisions-target=option]"
    assert_select "button.question__option[aria-keyshortcuts='2'][data-decisions-target=option]"
    assert_select ".question__dismiss button[aria-keyshortcuts=D]", /Deny\s+D/
    assert_select ".decision__keys", /You can also pick an option by pressing its number/

    post chat_tool_call_answer_path(chat, question), params: { choice: "1" }, headers: { "HTTP_REFERER" => decisions_url(selected: question.id) }
    follow_redirect!
    assert_redirected_to decisions_path(selected: ruby_llm_tool_calls(:ticket_request).id)
  end

  test "with single keys turned off, the card offers no letter or number keys and Enter still approves" do
    @user.update!(single_key_shortcuts: false)
    stub_replies tool_call(:ask_person, question: "Which price should we use?", options: [ { label: "List", then: "" }, { label: "Promotional", then: "" } ], recommended: 0, reason: "It’s in the contract."),
      "OK."
    question = @user.chats.start("Prepare a quote", model: ChatModel.default_for(@user)).tap { respond(it) }.reload.undecided_tool_calls.sole

    get decisions_path

    assert_select "main [aria-keyshortcuts]", count: 0
    assert_select ".decision__pager [title]", count: 0
    assert_select "main kbd", count: 1
    assert_select ".decision__keys", "You can also approve the open decision with Enter. Shortcuts are off while you type a reason."

    get decisions_path(selected: question.id)

    assert_select "main [aria-keyshortcuts]", count: 0
    assert_select ".decision__keys", count: 0
  end

  test "a notification's decision decided elsewhere by the time it's opened gives way to the next one" do
    named = ruby_llm_tool_calls(:ticket_request)
    post chat_tool_call_approval_path(chats(:ticket_request), named)

    get decisions_path(selected: named.id)

    assert_redirected_to decisions_path(selected: ruby_llm_tool_calls(:support_tickets_run).id)
  end

  test "an unknown decision opens the first one waiting, and with none waiting the empty page" do
    get decisions_path(selected: "999999999")
    assert_redirected_to decisions_path(selected: ruby_llm_tool_calls(:ticket_request).id)

    @user.pending_decisions.each { post chat_tool_call_approval_path(it.message.chat, it) }
    get decisions_path(selected: "999999999")
    assert_response :success
    assert_select ".sheet__lede", /Nothing is waiting for you/
  end

  test "more decisions in the list cost no more queries" do
    queries = -> { queries_during { get decisions_path(selected: ruby_llm_tool_calls(:ticket_request).id) } }
    queries.call
    before = queries.call

    stub_replies tool_call(:ask_person, question: "Which price should we use?", options: [ { label: "List", then: "" }, { label: "Promotional", then: "" } ], recommended: 0), "OK."
    @user.chats.start("Prepare a quote", model: ChatModel.default_for(@user)).tap { respond(it) }
    stub_replies tool_call(:fake_tools_create_ticket, title: "Late delivery", body: "Metro Yards"), "OK."
    @user.chats.start("Open a ticket", model: ChatModel.default_for(@user), permission_mode: "ask").tap { respond(it) }

    assert_equal 5, @user.pending_decisions.count
    assert_equal before, queries.call
  end

  private
    def queries_during(&)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
      count
    end

    def sign_in_with_nothing_waiting
      within_account accounts(:acme)
      sign_in_as identities(:amy)
      @user = users(:amy_acme)
    end
end
