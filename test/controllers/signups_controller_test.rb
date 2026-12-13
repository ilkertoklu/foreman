require "test_helper"

class SignupsControllerTest < ActionDispatch::IntegrationTest
  test "someone without an account can still sign out here, since the front page and the menu both send them back to this form" do
    sign_in_as Identity.create!(email_address: "sam@newco.example")
    get new_signup_path

    assert_select "h1", "Create your account"
    assert_select "#signup_name"
    assert_select ".auth__footer", /sam@newco/
    assert_select ".auth__footer form[action=?] button", session_path, text: "Sign out"
  end

  test "someone already in an account names only the new one and can go back to their accounts" do
    sign_in_as identities(:zoe)

    get new_signup_path

    assert_select "h1", "Open a new account"
    assert_select "#signup_account_name[autofocus]"
    assert_select "#signup_name", count: 0
    assert_select ".auth__footer a[href=?]", session_menu_path, text: "Back to your accounts"
    assert_select "form[action=?]", session_path, count: 0
  end

  test "a new account keeps the name the person already goes by" do
    sign_in_as identities(:zoe)

    post signup_path, params: { signup: { account_name: "Initech" } }

    assert_redirected_to root_url(script_name: Account.last.slug)
    assert_equal users(:zoe_globex).name, Account.last.users.sole.name
  end

  test "create makes an account owned by the signed in identity" do
    sign_in_as identities(:zoe)

    assert_difference -> { Account.count }, 1 do
      post signup_path, params: { signup: { name: "Zoe King", account_name: "Initech" } }
    end

    account = Account.last
    assert_redirected_to root_url(script_name: account.slug)
    assert account.users.find_by!(identity: identities(:zoe)).owner?
  end

  test "create shows errors" do
    sign_in_as identities(:zoe)

    assert_no_difference -> { Account.count } do
      post signup_path, params: { signup: { name: "Zoe", account_name: "" } }
    end

    assert_response :unprocessable_content
    assert_select ".alert--destructive .alert__title", "Couldn’t create the account"
    assert_select ".alert--destructive", /Account name/
  end

  test "a refused account name is marked on its field and points at why" do
    sign_in_as identities(:zoe)

    post signup_path, params: { signup: { name: "Zoe", account_name: " " } }

    assert_select "#signup_account_name[aria-invalid=true][aria-describedby=signup_account_name_error]"
    assert_select "#signup_account_name_error.field__error", "Account name can’t be blank"
    assert_select "#signup_account_name[autofocus]"
    assert_select "#signup_name[aria-invalid], #signup_name[autofocus]", count: 0
  end

  test "a refused name is marked on its own field, not the account's" do
    sign_in_as Identity.create!(email_address: "sam@newco.example")

    assert_no_difference -> { Account.count } do
      post signup_path, params: { signup: { name: " ", account_name: "Initech" } }
    end

    assert_select "#signup_name[aria-invalid=true][aria-describedby=signup_name_error]"
    assert_select "#signup_name_error.field__error", "Name can’t be blank"
    assert_select "#signup_account_name[aria-invalid]", count: 0
  end

  test "a recipe picked on the home page waits through sign-up and opens in the new account" do
    get new_signup_path(recipe: "morning_briefing")
    assert_redirected_to new_session_url

    post session_path, params: { email_address: "sam@newco.example" }
    post session_magic_link_path, params: { code: Identity.find_by!(email_address: "sam@newco.example").magic_links.last.code }
    assert_redirected_to new_signup_url(recipe: "morning_briefing")

    follow_redirect!
    assert_select ".auth__note", "You picked the “#{Agent::Recipe.find("morning_briefing").name}” recipe. Once you create the account, a new agent page opens filled in from it. Nothing runs until you save."
    assert_select "input[type=hidden][name=recipe][value=morning_briefing]"

    post signup_path, params: { recipe: "morning_briefing", signup: { name: "Sam Carter", account_name: "Newco" } }
    assert_redirected_to new_agents_recipe_setup_url("morning_briefing", script_name: Account.last.slug)
  end

  test "someone already in one account goes straight to the recipe" do
    sign_in_as identities(:zoe)

    get new_signup_path(recipe: "morning_briefing")
    assert_redirected_to new_agents_recipe_setup_url("morning_briefing", script_name: accounts(:globex).slug)
  end

  test "someone in several accounts picks which one the recipe goes to" do
    accounts(:acme).users.create!(identity: identities(:zoe), name: "Zoe King")
    sign_in_as identities(:zoe)

    get new_signup_path(recipe: "morning_briefing")

    assert_response :success
    assert_select "h1", "Which account should get the “#{Agent::Recipe.find("morning_briefing").name}” agent?"
    assert_select "title", /Choose an account for the agent/
    assert_select "a[href=?] .auth__account-name", new_agents_recipe_setup_url("morning_briefing", script_name: accounts(:acme).slug), text: "Set it up in #{accounts(:acme).name}"
    assert_select "a[href=?]", new_agents_recipe_setup_url("morning_briefing", script_name: accounts(:globex).slug)
    assert_select ".auth__note", count: 0
    assert_select "form[action=?][aria-labelledby=new_account_title]", signup_path
    assert_select "#new_account_title", "Or open a new account"
    assert_select "#signup_account_name[autofocus]", count: 0
    assert_select "input[type=hidden][name=recipe][value=morning_briefing]"
  end

  test "an unknown recipe is left behind" do
    sign_in_as identities(:zoe)

    get new_signup_path(recipe: "missing")
    assert_response :success
    assert_select ".auth__note", count: 0
    assert_select "input[name=recipe]", count: 0

    post signup_path, params: { recipe: "missing", signup: { name: "Zoe King", account_name: "Initech" } }
    assert_redirected_to root_url(script_name: Account.last.slug)
  end
end
