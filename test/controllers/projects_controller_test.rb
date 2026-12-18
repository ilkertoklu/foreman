require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @chat = users(:amy_acme).chats.start("Summarize the budget line items", model: ChatModel.default_for(users(:amy_acme)))
    respond(@chat)
  end

  test "moving a chat into a project lets teammates read it, not act on it" do
    sign_in_as identities(:amy)
    patch chat_project_path(@chat), params: { chat: { project_id: projects(:budget).id } }
    assert_equal projects(:budget), @chat.reload.project

    sign_in_as identities(:mike)
    get project_path(projects(:budget))
    assert_select "#project_chats a", /Summarize the budget line items/

    get chat_path(@chat)
    assert_response :success
    assert_select ".chat-main--readonly"
    assert_select "#composer", count: 0
    assert_select ".badge", "Read-only"

    post chat_messages_path(@chat), params: { message: { content: "Let me write too" } }
    assert_response :not_found
    patch chat_title_path(@chat), params: { chat: { title: "I changed it" } }, as: :turbo_stream
    assert_response :not_found
  end

  test "a project's page keeps no files of its own, since tools are searched live" do
    sign_in_as identities(:amy)
    get project_path(projects(:budget))

    assert_select "input[type=file]", count: 0
  end

  test "a project's page leads to its instructions, templates and settings, and starts a chat or an agent in it" do
    sign_in_as identities(:mike)
    get project_path(projects(:budget))

    assert_select "h1", "2026 budget"
    assert_select ".crumbs a[href=?]", projects_path, "Projects"
    assert_select "#project_audience", "Everyone in Acme"
    assert_select "a[href=?]", project_instructions_path(projects(:budget)), /Instructions/
    assert_select "a[href=?]", project_instructions_path(projects(:budget), anchor: "templates"), /Templates/
    assert_select "a[href=?]", edit_project_path(projects(:budget)), "Settings"
    assert_select "a.btn[href=?]", new_chat_path(project_id: projects(:budget).id), "New chat here"
    assert_select "a[href=?]", agents_recipes_path(project_id: projects(:budget).id), "New agent here"
    assert_select "#chats_title", "Chats"
    assert_select "#chats_title + .sheet__note", "0 chats"
    assert_select ".empty", /No chats in this project yet/
    assert_select "#people_title", "People and guests"
    assert_select "#project-menu", count: 0
  end

  test "a project's page lists the agents working in it" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    sign_in_as identities(:amy)

    get project_path(projects(:budget))

    assert_select "#project_agents a[href=?]", agent_path(agent), /#{agent.name}/
    assert_select "#agents_title + .sheet__note", "1 agent"
  end

  test "a project's heading is where a rename by someone else shows up live" do
    sign_in_as identities(:mike)
    get project_path(projects(:budget))

    assert_select "h1[data-project-name=?]", projects(:budget).id.to_s, projects(:budget).name
  end

  test "the people on a project are listed by their role in the account, and who started it says so as well" do
    sign_in_as identities(:mike)
    get project_path(projects(:budget))

    assert_select "##{dom_id(users(:mike_acme), :project_person)} .sheet__row-note", "Member · started the project"
    assert_select "##{dom_id(users(:amy_acme), :project_person)} .sheet__row-note", "Owner"
  end

  test "the account's own project, which takes no guests, never calls a chat open to guests" do
    chat = users(:amy_acme).chats.start("Announcement", model: ChatModel.default_for(users(:amy_acme)), project: accounts(:acme).hq)
    Chat::GuestShare.new(chat: chat).save!(validate: false)
    shown = users(:amy_acme).chats.start("Where is the budget?", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    shown.show_to_guests

    sign_in_as identities(:amy)

    get project_path(accounts(:acme).hq)
    assert_select "##{dom_id(chat, :project_row)}", text: /guest/, count: 0
    assert_select ".project__hint", /except guests/

    get project_path(projects(:budget))
    assert_select "##{dom_id(shown, :project_row)} .sheet__row-note", /shown to guests/
  end

  test "taking a chat out of the project makes it private again" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:amy)

    patch chat_project_path(@chat), params: { chat: { project_id: "" } }
    assert_nil @chat.reload.project
    assert_match "only you can see it", flash[:notice]

    sign_in_as identities(:mike)
    get chat_path(@chat)
    assert_redirected_to chats_path
  end

  test "an agent's run stays where its agent is" do
    run = agents(:daily_summary).start_run(trigger: :manual)
    sign_in_as identities(:amy)

    get chat_path(run)
    assert_select "#composer_move_chat", count: 0
    assert_select "[commandfor=composer_move_chat]", count: 0

    patch chat_project_path(run), params: { chat: { project_id: projects(:budget).id } }
    assert_nil run.reload.project
    assert_match "runs stay with their agent", flash[:alert]
  end

  test "a project without a name points its field at the error" do
    sign_in_as identities(:amy)

    post projects_path, params: { project: { name: "" } }

    assert_response :unprocessable_content
    assert_select "#project_name[aria-invalid=true][aria-describedby=project_name_error]"
    assert_select "#project_name_error.field__error"
  end

  test "a project that can't be saved puts the cursor on the first field to fix, every time it comes back" do
    sign_in_as identities(:amy)

    patch project_path(projects(:budget)), params: { project: { name: " ", description: "a" * (Project::MAX_DESCRIPTION + 1) } }

    assert_response :unprocessable_content
    assert_select ".field_with_errors[data-controller=autofocus][data-autofocus-render-value=?] > #project_name[autofocus]", request.request_id
    assert_select "form [autofocus]", 1
  end

  test "a field the form already focuses isn't marked twice" do
    sign_in_as identities(:amy)

    post projects_path, params: { project: { name: "" } }

    assert_equal 1, response.body[/<input[^>]*id="project_name"[^>]*>/].scan(/\sautofocus\b/).size
  end

  test "each reason a project can't be saved is said on its own line" do
    sign_in_as identities(:amy)

    post projects_path, params: { project: { name: "", description: "a" * (Project::MAX_DESCRIPTION + 1) } }

    assert_response :unprocessable_content
    assert_select ".alert__description p", count: 2
  end

  test "the new project form asks for a name, a description, who sees it and who's on it, and nothing else" do
    sign_in_as identities(:mike)
    get new_project_path

    assert_select "#project_name[autofocus][required]"
    assert_select "#project_description"
    assert_select "input[name='project[all_access]'][value=false][checked]"
    assert_select "input[name='project[all_access]'][value=true]:not([checked])"
    assert_select "##{dom_id(users(:mike_acme), :project_person)}[checked][disabled]"
    assert_select "##{dom_id(users(:amy_acme), :project_person)}[checked][disabled]"
    assert_select "##{dom_id(users(:customer_acme), :project_person)}:not([checked]):not([disabled])"
    assert_select "textarea[name='project[instructions]']", count: 0
    assert_select "input[type=submit][value='Create the project']"
  end

  test "a new project starts with the people chosen on it" do
    sign_in_as identities(:mike)
    post projects_path, params: { project: { name: "Launch", all_access: false, person_ids: [ "", users(:customer_acme).id ] } }

    project = Project.find_by!(name: "Launch")
    assert_redirected_to project
    assert_equal users(:mike_acme), project.creator
    assert_equal [ users(:customer_acme) ], project.guests
  end

  test "a new project that can't be saved keeps the people ticked" do
    sign_in_as identities(:mike)
    post projects_path, params: { project: { name: "", person_ids: [ "", users(:customer_acme).id ] } }

    assert_response :unprocessable_content
    assert_select "##{dom_id(users(:customer_acme), :project_person)}[checked]"
  end

  test "project settings save as they change" do
    sign_in_as identities(:amy)
    patch project_path(projects(:budget)), params: { project: { name: "Budget", all_access: false, person_ids: [ "" ] } }, as: :turbo_stream

    assert_response :success
    assert_turbo_stream action: :replace, target: "project_settings_form" do
      assert_select "input[name='project[name]'][value=?]:not([aria-invalid])", "Budget"
      assert_select ".field__error", count: 0
    end
    assert_equal "Budget", projects(:budget).reload.name
    assert projects(:budget).invite_only?
    assert_empty projects(:budget).guests

    patch project_path(projects(:budget)), params: { project: { name: "" } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "project_settings_form", status: :unprocessable_content do
      assert_select "form[novalidate] input[name='project[name]'][aria-invalid=true][aria-describedby~=project_name_error]"
      assert_select "#project_name_error"
    end
  end

  test "a save that doesn't send the people leaves them on the project" do
    projects(:budget).accesses.create!(user: users(:mike_acme))
    sign_in_as identities(:amy)

    patch project_path(projects(:budget)), params: { project: { name: "Budget 2026" } }, as: :turbo_stream

    assert_response :success
    assert_equal [ users(:mike_acme) ], projects(:budget).reload.members
  end

  test "a project's instructions are written on their own page, not in the project's settings" do
    sign_in_as identities(:amy)
    get edit_project_path(projects(:budget))
    assert_select "textarea[name='project[instructions]']", count: 0
    patch project_path(projects(:budget)), params: { project: { instructions: "Keep it short." } }
    assert_nil projects(:budget).reload.instructions
  end

  test "a name or description too long is turned away" do
    sign_in_as identities(:amy)

    post projects_path, params: { project: { name: "a" * (Project::MAX_NAME + 1) } }
    assert_response :unprocessable_content
    post projects_path, params: { project: { name: "Launch", description: "a" * (Project::MAX_DESCRIPTION + 1) } }
    assert_select "#project_description[aria-invalid=true]"
  end

  test "a rename left blank keeps the saved name in the heading" do
    sign_in_as identities(:amy)

    patch project_path(projects(:budget)), params: { project: { name: "" } }

    assert_select "h1", "Project settings"
    assert_select ".crumbs a[href=?]", project_path(projects(:budget)), projects(:budget).name
  end

  test "a new chat can start in a project" do
    sign_in_as identities(:amy)

    post chats_path, params: { chat: { content: "Expense table", model: "fake:fake-model", project_id: projects(:budget).id } }
    assert_equal projects(:budget), Chat.last.project
  end

  test "other accounts can't see projects or their chats" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:zoe)
    within_account accounts(:globex)

    get project_path(projects(:budget))
    assert_response :not_found
    get chat_path(@chat)
    assert_redirected_to chats_path
  end

  test "only the creator or an owner manages a project; deleting keeps its chats" do
    @chat.update!(project: projects(:budget))

    sign_in_as identities(:mike)
    patch project_path(projects(:budget)), params: { project: { name: "2026 budget plan" } }
    assert_equal "2026 budget plan", projects(:budget).reload.name

    sign_in_as identities(:amy)
    get edit_project_path(projects(:budget))
    assert_select "section#project_deletion form[action=?] input[name=_method][value=delete]", project_path(projects(:budget))

    delete project_path(projects(:budget))
    assert_redirected_to projects_path
    assert Chat.exists?(@chat.id)
    assert_nil @chat.reload.project_id
  end

  test "members can't delete someone else's project" do
    project = users(:amy_acme).projects.create!(name: "Amy's project")
    sign_in_as identities(:mike)

    delete project_path(project)
    assert_response :forbidden
  end

  test "an invite-only project hides from the others, with its chats, until they're invited" do
    sign_in_as identities(:amy)
    projects(:budget).update!(creator: users(:amy_acme))
    @chat.update!(project: projects(:budget))

    patch project_path(projects(:budget)), params: { project: { name: "Budget", all_access: false } }
    assert_redirected_to project_path(projects(:budget))
    assert projects(:budget).reload.invite_only?

    get project_path(projects(:budget))
    assert_select "#project_audience", "Only people who are invited"
    assert_select "#project_people .sheet__row", 2
    assert_select "##{dom_id(users(:customer_acme), :project_person)}", /Guest/
    get projects_path
    assert_select "##{dom_id(projects(:budget), :row)}", /Only people who are invited · 1 chat · 0 agents/

    sign_in_as identities(:mike)
    get projects_path
    assert_select ".projects__row", count: 1, text: /Acme/
    get project_path(projects(:budget))
    assert_response :not_found
    get chat_path(@chat)
    assert_redirected_to chats_path
    get new_chat_path(project_id: projects(:budget).id)
    assert_select "input[name='chat[project_id]'][value=?]", projects(:budget).id.to_s, count: 0

    sign_in_as identities(:amy)
    patch project_path(projects(:budget)), params: { project: { person_ids: [ "", users(:mike_acme).id ] } }
    assert_redirected_to project_path(projects(:budget))
    assert_equal [ users(:mike_acme) ], projects(:budget).members

    sign_in_as identities(:mike)
    get project_path(projects(:budget))
    assert_response :success
    assert_select "##{dom_id(users(:mike_acme), :project_person)}", /Member/
    get chat_path(@chat)
    assert_response :success

    sign_in_as identities(:amy)
    patch project_path(projects(:budget)), params: { project: { person_ids: [ "" ] } }
    assert_empty projects(:budget).reload.members

    patch project_path(projects(:budget)), params: { project: { name: "Budget", all_access: true } }
    assert_not projects(:budget).reload.invite_only?
    get project_path(projects(:budget))
    assert_select "#project_audience", "Everyone in Acme"
    assert_select "#project_people .sheet__row", accounts(:acme).members.count
  end

  test "only the project's creator and owners choose its people, and only from the account" do
    project = users(:amy_acme).projects.create!(name: "Private", all_access: false)
    project.accesses.create!(user: users(:mike_acme))
    sign_in_as identities(:mike)

    get project_path(project)
    assert_select "a[href=?]", edit_project_path(project), count: 0
    get edit_project_path(project)
    assert_response :forbidden
    patch project_path(project), params: { project: { person_ids: [ "" ] } }
    assert_response :forbidden
    assert_equal [ users(:mike_acme) ], project.reload.members

    sign_in_as identities(:amy)
    patch project_path(project), params: { project: { person_ids: [ "", users(:mike_acme).id, users(:zoe_globex).id ] } }
    assert_equal [ users(:mike_acme) ], project.reload.members
  end

  test "a new project can start invite-only" do
    sign_in_as identities(:amy)
    post projects_path, params: { project: { name: "Private", all_access: false } }

    assert Project.find_by!(name: "Private").invite_only?
  end

  test "the account's own project shows everyone and the account's instructions and templates, and can't be deleted or renamed" do
    accounts(:acme).update!(instructions: "Keep replies short.")
    hq = projects(:acme_hq)

    sign_in_as identities(:mike)
    get project_path(hq)
    assert_select "h1", "Acme"
    assert_select "#people_title", "People"
    assert_select "#project_person_user_#{users(:amy_acme).id}", /Amy Young/
    assert_select "#project_person_user_#{users(:customer_acme).id}", count: 0
    assert_select "a[href=?]", edit_project_path(hq), count: 0
    get project_instructions_path(hq)
    assert_select ".instructions__read", "Keep replies short."
    assert_select "section#templates form", count: 0

    sign_in_as identities(:amy)
    get project_instructions_path(hq)
    assert_select "form[action=?] textarea[name='account[instructions]']", account_instructions_path, text: /Keep replies short/
    assert_select "section#templates form[action=?]", project_document_templates_path(hq), 3

    get edit_project_path(hq)
    assert_select "#project_deletion", count: 0
    assert_select "input[name='project[name]'][disabled]"
    assert_select "input[name='project[all_access]']", count: 0
    assert_select "input[name='project[person_ids][]']", count: 0

    patch project_path(hq), params: { project: { description: "Everyone's chats" } }
    assert_equal "Everyone's chats", hq.reload.description

    delete project_path(hq)
    assert_redirected_to project_path(hq)
    assert Project.exists?(hq.id)
  end

  test "a project's page counts the instructions and templates it reads: the account's for the HQ, its own for any other" do
    accounts(:acme).update!(instructions: "Keep replies short.")
    DocumentTemplate.upload(accounts(:acme), office_upload(:excel, filename: "Accounts.xlsx"))
    sign_in_as identities(:amy)

    get project_path(projects(:acme_hq))
    assert_select "a[href=?]", project_instructions_path(projects(:acme_hq)), /19 characters/
    assert_select "a[href=?]", project_instructions_path(projects(:acme_hq), anchor: "templates"), /1 template/

    get project_path(projects(:budget))
    assert_select "a[href=?]", project_instructions_path(projects(:budget)), /Not written yet/
    assert_select "a[href=?]", project_instructions_path(projects(:budget), anchor: "templates"), /No templates/
  end

  test "the projects list counts each project's agents and the decisions waiting for you in it" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget), connection_ids: [ connect_fake_tools(users(:amy_acme)).id ])
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    agent.run_later(trigger: :webhook, input: "Open ticket").tap { respond(it) }
    sign_in_as identities(:amy)

    get projects_path

    assert_select "##{dom_id(projects(:budget), :row)}", /· 1 agent/
    assert_select "##{dom_id(projects(:budget), :row)}", /1 decision waiting/
    assert_select "##{dom_id(projects(:acme_hq), :row)}", text: /decisions? waiting/, count: 0
  end
end
