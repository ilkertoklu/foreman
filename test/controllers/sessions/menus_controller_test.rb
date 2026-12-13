require "test_helper"

class Sessions::MenusControllerTest < ActionDispatch::IntegrationTest
  test "requires sign in" do
    get session_menu_path
    assert_redirected_to new_session_url
  end

  test "lists accounts when there are several" do
    accounts(:globex).join(identities(:amy), name: "Amy")
    sign_in_as identities(:amy)

    get session_menu_path

    assert_response :success
    assert_select "a[href=?]", root_url(script_name: accounts(:acme).slug)
    assert_select "a[href=?]", root_url(script_name: accounts(:globex).slug)
  end

  test "goes to account creation without any account" do
    sign_in_as Identity.create!(email_address: "sam@new.example")

    get session_menu_path
    assert_redirected_to new_signup_path
  end
end
