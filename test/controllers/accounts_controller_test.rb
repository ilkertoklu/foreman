require "test_helper"

class AccountsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "show requires sign in" do
    get root_path
    assert_redirected_to new_session_url(script_name: "")
  end

  test "members past their first agent land on a new chat" do
    users(:mike_acme).skip_first_agent
    sign_in_as identities(:mike)

    get root_path
    assert_response :success
    assert_select "h1", "What should we do today, Mike?"
  end

  test "another account's pages are not found" do
    sign_in_as identities(:zoe)

    get root_path
    assert_response :not_found
  end

  test "an unknown account is not found" do
    sign_in_as identities(:amy)

    get root_url(script_name: "/9999999")
    assert_response :not_found
  end

  test "a page without an account goes to the account menu" do
    sign_in_as identities(:amy)

    get users_url(script_name: "")
    assert_redirected_to session_menu_url(script_name: "")
  end

  test "owners rename the account" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { name: "Acme Inc." } }

    assert_redirected_to edit_account_path
    assert_equal "Acme Inc.", accounts(:acme).reload.name
  end

  test "a rejected name keeps the saved one in the header" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { name: "" } }

    assert_response :unprocessable_content
    assert_select "#user-menu [data-account-name]", text: accounts(:acme).name
  end

  test "a renamed account shows its new name around the page as soon as it saves" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { name: "Acme Inc." } }, as: :turbo_stream

    assert_response :success
    assert_equal "Acme Inc.", accounts(:acme).reload.name
    assert_turbo_stream(action: :update, targets: "[data-account-name]") { assert_select "template", "Acme Inc." }
    assert_turbo_stream(action: :update, targets: "head title") { assert_select "template", "Account · Acme Inc." }
  end

  test "an account's name is capped at 100 characters, while one saved before the cap still lets the rest save" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { name: "a" * (Account::MAX_NAME + 1) } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "Account name", response.body
    assert_equal "Acme", accounts(:acme).reload.name

    accounts(:acme).update_column :name, "a" * (Account::MAX_NAME + 1)
    patch account_path, params: { account: { web_search_enabled: "1" } }, as: :turbo_stream
    assert_response :success
    assert accounts(:acme).reload.web_search_enabled?
  end

  test "a refused name or credit budget comes back marked in its own form, and a switch leaves both forms alone" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { name: "" } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "account_name_form", status: :unprocessable_content do
      assert_select "input#account_name[aria-invalid=true]"
      assert_select "#account_name_error"
    end

    patch account_path, params: { account: { member_credit_budget: "0" } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "member_credit_budget_form", status: :unprocessable_content do
      assert_select "input#account_member_credit_budget[aria-invalid=true]"
      assert_select "#account_member_credit_budget_error"
    end
    assert_nil accounts(:acme).reload.member_credit_budget

    patch account_path, params: { account: { web_search_enabled: "1" } }, as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream", count: 0
  end

  test "the account's instructions are no longer set here" do
    sign_in_as identities(:amy)

    get edit_account_path
    assert_select "textarea[name='account[instructions]']", count: 0

    patch account_path, params: { account: { name: "Acme", instructions: "Give amounts before tax." } }
    assert_nil accounts(:acme).reload.instructions
  end

  test "the page saves each section as it changes, with no save button" do
    sign_in_as identities(:amy)

    get edit_account_path

    assert_select "h1", "Account"
    assert_select ".sheet__lede [data-account-name]", "Acme"
    assert_select "[data-controller=autosave] form[data-autosave-target=form] input[name='account[name]'][maxlength=?]", Account::MAX_NAME.to_s
    assert_select "input[name='account[member_credit_budget]']", count: 0
    assert_select "input[type=submit][value=Save]", count: 0
  end

  test "without billing, the account page names no credits, plan or payments" do
    sign_in_as identities(:amy)

    without_billing { get edit_account_path }

    assert_select "#policies", text: /Web search/
    assert_select "main", text: /credit|the plan|payment/i, count: 0
  end

  test "the page names the people in the account and offers opening another account last" do
    sign_in_as identities(:amy)

    get edit_account_path

    assert_select "#account .field__hint", /The account has #{accounts(:acme).members.count} people/
    assert_select "#new_account a[href=?]", new_signup_path(script_name: ""), "New account"
    assert_select "#new_account + * #account_deletion:last-child"
  end

  test "members can't change settings" do
    sign_in_as identities(:mike)

    get edit_account_path
    assert_response :forbidden

    patch account_path, params: { account: { name: "Hacked" } }
    assert_response :forbidden
    assert_equal "Acme", accounts(:acme).reload.name
  end

  test "owners set a budget for everyone" do
    sign_in_as identities(:amy)

    patch account_path, params: { account: { member_credit_budget: 250 } }

    assert_redirected_to edit_account_path
    assert_equal 250, accounts(:acme).reload.member_credit_budget
    assert_equal 250, users(:mike_acme).monthly_credit_budget
  end

  test "owners allow web search for the account, and turn it off again" do
    sign_in_as identities(:amy)
    get edit_account_path
    assert_select "#policies input[name='account[web_search_enabled]'][type=checkbox][role=switch]:not([checked])"

    patch account_path, params: { account: { web_search_enabled: "1" } }, as: :turbo_stream
    assert accounts(:acme).reload.web_search_enabled?

    patch account_path, params: { account: { web_search_enabled: "0" } }, as: :turbo_stream
    assert_not accounts(:acme).reload.web_search_enabled?
  end

  test "owners let the assistant run code, which it may until they turn it off" do
    sign_in_as identities(:amy)
    get edit_account_path
    assert_select "#policies input[name='account[code_execution_enabled]'][type=checkbox][checked]"

    patch account_path, params: { account: { code_execution_enabled: "0" } }, as: :turbo_stream
    assert_not accounts(:acme).reload.code_execution_enabled?

    patch account_path, params: { account: { code_execution_enabled: "1" } }, as: :turbo_stream
    assert accounts(:acme).reload.code_execution_enabled?
  end

  test "the changes switch is on while changes are allowed, and turning it off closes them for everyone" do
    sign_in_as identities(:amy)
    get edit_account_path
    assert_select "#policies input[type=hidden][name='account[changes_disabled]'][value='1'] + input#account_changes_enabled[name='account[changes_disabled]'][value='0'][checked]"
    get profile_assistant_path
    assert_select "#permission_limit select[name='account[allow_everything_enabled]'] option[selected][value=false]", "Allow edits"

    patch account_path, params: { account: { changes_disabled: "1", allow_everything_enabled: "1" } }, as: :turbo_stream
    assert accounts(:acme).reload.changes_disabled?
    assert accounts(:acme).allow_everything_enabled?

    get edit_account_path
    assert_select "input#account_changes_enabled:not([checked])"

    patch account_path, params: { account: { changes_disabled: "0", allow_everything_enabled: "0" } }, as: :turbo_stream
    assert_not accounts(:acme).reload.changes_disabled?
    assert_not accounts(:acme).allow_everything_enabled?
  end

  test "an owner can't change or delete an account they aren't in" do
    sign_in_as identities(:amy)
    globex = accounts(:globex)
    within_account globex

    patch account_path, params: { account: { name: "Taken over", web_search_enabled: "1" } }, as: :turbo_stream
    assert_response :not_found
    delete account_path, params: { confirmation: globex.name }
    assert_response :not_found

    assert_equal [ globex.name, false ], globex.reload.values_at(:name, :web_search_enabled)
    assert globex.users.active.exists?
  end

  test "members can't turn anything on or off" do
    sign_in_as identities(:mike)

    patch account_path, params: { account: { web_search_enabled: "1", changes_disabled: "0" } }, as: :turbo_stream

    assert_response :forbidden
    assert_not accounts(:acme).reload.web_search_enabled?
  end

  test "an owner deletes the account and everything in it" do
    account = accounts(:acme)
    connect_fake_tools(users(:amy_acme))
    users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme))).tap { respond(it) }.update!(project: projects(:budget))
    respond(agents(:daily_summary).tap { it.update!(project: projects(:budget)) }.run_later)
    projects(:budget).tap { it.update!(all_access: false) }.accesses.create!(user: users(:mike_acme))
    account.purchases.for_top_up.tap { it.update!(user: users(:amy_acme)) }.complete(reference: "ref")
    account.charge_usage
    sign_in_as identities(:amy)

    delete account_path, params: { confirmation: " Acme " }

    assert_redirected_to session_menu_url(script_name: "")
    get chats_path
    assert_response :not_found, "access ends before the deleting does"

    perform_enqueued_jobs only: Account::IncinerationJob
    assert_not Account.exists?(account.id)
    assert_empty Chat.where(account_id: account.id)
    assert_empty Agent.where(account_id: account.id)
    assert_empty Connection.where(account_id: account.id)
    assert_empty RubyLLM::ActiveRecord::Usage.where(owner_type: "Account", owner_id: account.id)
    assert Identity.exists?(identities(:amy).id), "the person stays; only this account goes"
  end

  test "the organisation page offers an owner deleting the account last, behind a dialog that asks for the account's name" do
    sign_in_as identities(:amy)

    get edit_account_path

    assert_select "#account_deletion button[data-action='dialog#open']", "Delete the account"
    assert_select "#account_deletion dialog form[action=?] input[name=_method][value=delete]", account_path
    assert_select "#account_deletion dialog strong[data-account-name]", "Acme"
    assert_select "#account_deletion dialog form#delete_account_form input[name=confirmation][required]"
    assert_select "#confirmation[aria-invalid]", count: 0
  end

  test "the account stays when the name typed doesn't match" do
    sign_in_as identities(:amy)

    [ nil, "", "acme", "Globex" ].each do |typed|
      delete account_path, params: { confirmation: typed }

      assert_redirected_to edit_account_path(anchor: "account_deletion")
      assert_equal "The name you typed doesn’t match the account’s name, so the account wasn’t deleted.", flash[:alert]
    end
    assert_no_enqueued_jobs only: Account::IncinerationJob
    get chats_path
    assert_response :success
  end

  test "a mistyped name keeps the dialog open, with the reason on the field" do
    sign_in_as identities(:amy)

    delete account_path, params: { confirmation: "acme" }, as: :turbo_stream

    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "delete_account_form", status: :unprocessable_content do
      assert_select "input#confirmation[value=acme][aria-invalid=true][autofocus][aria-describedby=confirmation_error]"
      assert_select "#confirmation_error", "The name you typed doesn’t match the account’s name, so the account wasn’t deleted."
      assert_select "strong[data-account-name]", "Acme"
    end
    assert_no_enqueued_jobs only: Account::IncinerationJob
  end

  test "members can't delete the account" do
    sign_in_as identities(:mike)

    delete account_path, params: { confirmation: "Acme" }

    assert_response :forbidden
    assert Account.exists?(accounts(:acme).id)
  end
end
