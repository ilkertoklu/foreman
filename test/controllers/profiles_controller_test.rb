require "test_helper"

class ProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "settings open on a table of contents: the person's pages, then the account's, each with what is there" do
    get profile_path

    assert_select "h1", "Settings"
    assert_select "title", /\ASettings/
    assert_select "#user-menu a[href=?][aria-current=page]", profile_path, /\ASettings\b/
    assert_select "#settings_personal + .settings__lede + .settings-index__list .settings-index__name", 5
    assert_select ".settings-index__entry", /Profile — change the name your team sees/
    assert_select ".settings-index__name[href=?]", connections_path, "Connections"
    assert_select "#settings_account", accounts(:acme).name
    assert_select "#settings_account ~ .settings-index__list .settings-index__name", 1
    assert_select ".settings-index__name[href=?]", users_path, "People"
    assert_select ".settings-index__name[href=?]", billing_path, count: 0
    assert_select ".settings-index__entry", /Security.*\d+ sessions?/m
    assert_select ".settings-index__entry", /Connections.*(No services connected|\d+ connected)/m
    assert_select ".settings-index__entry", /People.*\d+ members?/m
    assert_select ".crumbs", count: 0
  end

  test "an owner's table of contents holds the account's pages too, with their state" do
    sign_in_as identities(:amy)

    get profile_path

    assert_select "#settings_account ~ .settings-index__list .settings-index__name", 4
    assert_select ".settings-index__entry", /Billing.*Professional|Billing.*No plan/m
    assert_select ".settings-index__entry", /People.*member/m
  end

  test "without billing, an owner's settings don't list Billing" do
    sign_in_as identities(:amy)

    without_billing { get profile_path }

    assert_select "#settings_account ~ .settings-index__list .settings-index__name", 3
    assert_select ".settings-index__name", text: "Billing", count: 0
  end

  test "a member changes their name" do
    get edit_profile_path
    assert_select "h1", "Profile"
    assert_select "title", /\AProfile/
    assert_select ".crumbs a[href=?]", profile_path, "Settings"
    assert_select "nav[aria-label=Settings] [aria-current=page]", "Profile"
    assert_select "#user-menu a[href=?][aria-current=page]", profile_path, /\ASettings\b/
    assert_select ".menu a[href^='mailto:support@foreman.example']", "Help and support"

    patch profile_path, params: { user: { name: "Mike Davis" } }

    assert_redirected_to edit_profile_path
    assert_equal "Mike Davis", users(:mike_acme).reload.name
  end

  test "the name saves itself, with no save button" do
    get edit_profile_path
    assert_select "section[data-controller=autosave] form[data-autosave-target=form] input[name='user[name]']"
    assert_select "main input[type=submit]", count: 0

    patch profile_path, params: { user: { name: "Mike Davis" } }, as: :turbo_stream
    assert_response :success
    assert_turbo_stream(action: :replace, target: "user_name_form") { assert_select ".field__error", count: 0 }
    assert_equal "Mike Davis", users(:mike_acme).reload.name

    patch profile_path, params: { user: { name: " " } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "user_name_form", status: :unprocessable_content do
      assert_select "input#user_name[aria-invalid=true][aria-describedby=user_name_error][autofocus]"
      assert_select "#user_name_error"
    end
    assert_equal "Mike Davis", users(:mike_acme).reload.name
  end

  test "the profile is only who the person is: devices, the sign-in address and notifications have pages of their own" do
    get edit_profile_path

    assert_select "nav[aria-label=Settings] a[href=?]", profile_security_path, "Security"
    assert_select "#sessions, #notifications, #account_deletion", count: 0
    assert_select ".settings__row", text: /#{Regexp.escape(identities(:mike).email_address)}/, count: 0
  end

  test "a form from a page opened before it changed reloads that page rather than being refused as a bad request" do
    stale = { user: { push_decisions: "0" } }

    assert_error_reported(ActionController::ParameterMissing) do
      patch profile_path, params: stale, as: :turbo_stream, headers: { "Referer" => edit_profile_url }
    end
    assert_redirected_to edit_profile_url
    assert_response :see_other
    assert_match(/reloaded/, flash[:alert])

    patch profile_path, params: stale
    assert_response :bad_request

    assert users(:mike_acme).reload.push_decisions?
  end

  test "a blank name is refused" do
    patch profile_path, params: { user: { name: " " } }

    assert_response :unprocessable_content
    assert_select ".field__error"
  end

  test "a name too long for the lists it shows in is refused, while one saved before the limit doesn't block the person's other changes" do
    patch profile_path, params: { user: { name: "A" * (User::MAX_NAME + 1) } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match(/is too long/, response.body)

    users(:mike_acme).update_column :name, "A" * (User::MAX_NAME + 1)
    patch profile_instructions_path, params: { user: { instructions: "Keep it short." } }, as: :turbo_stream
    assert_response :success
  end

  test "a member reads this month's spending against their budget in the usage panel, not on the profile" do
    accounts(:acme).update!(member_credit_budget: 80)
    accounts(:acme).credit_charges.create!(user: users(:mike_acme), amount: 7)

    get profile_path

    assert_select "#spending", count: 0
    assert_select "#usage_limit_budget .usage-limit__amount", "7 / 80 credits"
    assert_select "#usage_panel a", text: "Usage details", count: 0
  end
end
