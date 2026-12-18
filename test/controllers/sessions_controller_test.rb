require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "the page the public site's start button leads to speaks to a new person as well as a known one" do
    get new_session_path

    assert_response :success
    assert_select "h1", "Sign in or create an account"
    assert_select ".auth__lede", /If you have an account, you’re in. If not, we’ll create one together/
  end

  test "the sign in page inside an account leads out of it, however many slashes follow the account" do
    get "#{accounts(:acme).slug}/session/new"
    assert_redirected_to "/session/new"

    get "#{accounts(:acme).slug}//session/new"
    assert_redirected_to "/session/new"
  end

  test "someone sent here with a recipe picked on the public site sees that it came along" do
    get new_signup_path(recipe: "morning_briefing")
    follow_redirect!

    assert_select ".auth__note", "You picked the “#{Agent::Recipe.find("morning_briefing").name}” recipe. Once you sign in, a new agent page opens filled in from it. Nothing runs until you save."

    get new_signup_path(recipe: "missing")
    follow_redirect!

    assert_select ".auth__note", count: 0
  end

  test "a link prefetched on hover picks no recipe and is not where sign-in goes back to" do
    get new_signup_path(recipe: "morning_briefing"), headers: { "X-Sec-Purpose" => "prefetch" }
    assert_response :unauthorized
    assert_equal "text/plain", response.media_type

    get new_session_path
    assert_select ".auth__note", count: 0

    get new_signup_path(recipe: "morning_briefing")
    follow_redirect!
    assert_select ".auth__note", /You picked the “#{Agent::Recipe.find("morning_briefing").name}” recipe/
  end

  test "a page the browser prefetches is not where sign-in goes back to" do
    within_account accounts(:acme)
    get chats_path, headers: { "Sec-Purpose" => "prefetch;prerender" }

    assert_response :unauthorized
    assert_nil session[:return_to_after_authenticating]
  end

  test "create sends a sign in code to a known address" do
    assert_no_difference -> { Identity.count } do
      post session_path, params: { email_address: "AMY@acme.example" }
    end

    assert_redirected_to session_magic_link_path
    assert identities(:amy).magic_links.sole.for_sign_in?
  end

  test "an address gets at most five codes in fifteen minutes" do
    5.times { post session_path, params: { email_address: "amy@acme.example" } }

    assert_no_enqueued_emails do
      post session_path, params: { email_address: " Amy@acme.example" }
    end
    assert_redirected_to new_session_path
    assert_match "too many codes", flash[:alert]
  end

  test "create signs up a new address with the same response" do
    assert_difference -> { Identity.count }, 1 do
      post session_path, params: { email_address: "sam@newco.example" }
    end

    assert_redirected_to session_magic_link_path
    assert Identity.find_by!(email_address: "sam@newco.example").magic_links.sole.for_sign_up?
  end

  test "an invalid address is refused next to its field, which keeps what was typed" do
    post session_path, params: { email_address: "nope" }

    assert_response :unprocessable_content
    assert_nil flash[:alert]
    assert_select "#email_address[aria-invalid=true][aria-describedby=email_address_error][value=nope]"
    assert_select "#email_address_error.field__error", /doesn’t look like an email address/
  end

  test "a blank address is an invalid address, not a page that changed" do
    assert_no_difference -> { Identity.count } do
      post session_path, params: { email_address: " " }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }
    end

    assert_response :unprocessable_content
    assert_equal "text/html", response.media_type
    assert_select "#email_address_error"
  end

  test "someone who followed a join link while signed out is told which account they are about to join" do
    get join_path(accounts(:acme).join_code)
    assert_redirected_to new_session_url

    get new_session_path
    assert_select "h1", "Join Acme"
    assert_select ".auth__lede", /and join Acme/

    post session_path, params: { email_address: "nope" }
    assert_select "h1", "Join Acme"
  end

  test "a join link whose code no longer works leads to the plain sign in" do
    get join_path("stale-code")
    get new_session_path

    assert_select "h1", "Sign in or create an account"
  end

  test "the sign in button speaks as politely as the title" do
    get new_session_path

    assert_select "input[type=submit][value=?]", "Send a code"
  end

  test "signed in people skip the sign in page" do
    sign_in_as identities(:amy)

    get new_session_path
    assert_redirected_to session_menu_url
  end

  test "destroy signs out" do
    sign_in_as identities(:amy)

    delete session_path
    assert_redirected_to new_session_path

    get session_menu_path
    assert_redirected_to new_session_url
  end

  test "a session unused for three months signs out" do
    sign_in_as identities(:amy)
    identities(:amy).sessions.update_all(updated_at: 4.months.ago)

    get session_menu_path
    assert_redirected_to new_session_url
  end
end
