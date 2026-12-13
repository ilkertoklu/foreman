require "test_helper"

class JoinsControllerTest < ActionDispatch::IntegrationTest
  test "requires sign in and comes back after" do
    get join_path(accounts(:acme).join_code)
    assert_redirected_to new_session_url
  end

  test "joining makes the identity a member" do
    sign_in_as identities(:zoe)

    get join_path(accounts(:acme).join_code)
    assert_response :success

    post join_path(accounts(:acme).join_code), params: { name: "Zoe King" }
    assert_redirected_to root_url(script_name: accounts(:acme).slug)
    assert accounts(:acme).users.find_by!(identity: identities(:zoe)).member?
  end

  test "a blank name is asked for again rather than taken for a page that changed" do
    sign_in_as identities(:zoe)

    post join_path(accounts(:acme).join_code), params: { name: " " }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }

    assert_response :unprocessable_content
    assert_select "#name[aria-invalid=true][aria-describedby=name_error]"
    assert_select "#name_error.field__error", "Name can’t be blank"
    assert_not accounts(:acme).users.exists?(identity: identities(:zoe))
  end

  test "members go straight to the account" do
    sign_in_as identities(:mike)

    get join_path(accounts(:acme).join_code)
    assert_redirected_to root_url(script_name: accounts(:acme).slug)
  end

  test "an unknown code is not found" do
    sign_in_as identities(:zoe)

    get join_path("nope")
    assert_response :not_found
  end
end
