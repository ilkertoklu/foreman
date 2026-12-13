require "test_helper"

class Sessions::MagicLinksControllerTest < ActionDispatch::IntegrationTest
  test "show asks for an email first" do
    get session_magic_link_path
    assert_redirected_to new_session_path
  end

  test "a new code can be sent to the same address without typing it again" do
    request_code_for "amy@acme.example"
    first = identities(:amy).magic_links.sole

    get session_magic_link_path
    assert_select "form[action=?] input[name=email_address][value=?]", session_path, "amy@acme.example"

    post session_path, params: { email_address: "amy@acme.example" }
    assert_redirected_to session_magic_link_path
    assert_not_equal first, identities(:amy).magic_links.sole
  end

  test "a valid code signs in and goes to the account menu" do
    code = request_code_for "amy@acme.example"

    post session_magic_link_path, params: { code: code }

    assert_redirected_to session_menu_url
    follow_redirect!
    assert_redirected_to root_url(script_name: accounts(:acme).slug)
  end

  test "a sign up code continues to account creation" do
    code = request_code_for "sam@new.example"

    post session_magic_link_path, params: { code: code }
    assert_redirected_to new_signup_path
  end

  test "a wrong code is refused next to the field that holds it, which keeps what was typed" do
    request_code_for "amy@acme.example"

    post session_magic_link_path, params: { code: "000000" }

    assert_response :unprocessable_content
    assert_nil flash[:alert]
    assert_select "#code[aria-invalid=true][aria-describedby=code_error][value='000000']"
    assert_select "#code_error.field__error", "That code is wrong or has expired. Type it as it appears in the email, or ask for a new code below."
  end

  test "a wrong code reads the same whether or not the address has an account" do
    request_code_for "amy@acme.example"
    post session_magic_link_path, params: { code: "000000" }
    known = css_select("#code_error").text

    request_code_for "sam@new.example"
    post session_magic_link_path, params: { code: "000000" }

    assert_equal known, css_select("#code_error").text
  end

  test "a blank code is a wrong code, not a page that changed" do
    request_code_for "amy@acme.example"

    post session_magic_link_path, params: { code: " " }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }

    assert_response :unprocessable_content
    assert_equal "text/html", response.media_type
    assert_select "#code_error", /That code is wrong/
  end

  test "a code for a different address than the one typed here is rejected" do
    request_code_for "amy@acme.example"
    other_code = identities(:mike).magic_links.create!.code

    post session_magic_link_path, params: { code: other_code }

    assert_response :unprocessable_content
    get session_menu_path
    assert_redirected_to new_session_url
  end

  test "a new code replaces the old one" do
    old_code = request_code_for "amy@acme.example"
    new_code = request_code_for "amy@acme.example"

    post session_magic_link_path, params: { code: old_code }
    assert_response :unprocessable_content

    post session_magic_link_path, params: { code: new_code }
    assert_redirected_to session_menu_url
  end

  test "five wrong guesses burn the code" do
    code = request_code_for "amy@acme.example"
    wrong = code == "000000" ? "111111" : "000000"

    5.times { post session_magic_link_path, params: { code: wrong } }
    post session_magic_link_path, params: { code: code }

    assert_response :unprocessable_content
    assert_empty identities(:amy).magic_links
  end

  test "guessing someone else's code doesn't use it up" do
    request_code_for "amy@acme.example"
    mikes_code = identities(:mike).send_magic_link.code

    post session_magic_link_path, params: { code: mikes_code }

    assert identities(:mike).magic_links.exists?(code: mikes_code)
  end

  test "returns to the page that asked for sign in" do
    get users_url(script_name: accounts(:acme).slug)
    code = request_code_for "amy@acme.example"

    post session_magic_link_path(script_name: ""), params: { code: code }
    assert_redirected_to users_url(script_name: accounts(:acme).slug)
  end

  test "new people who came from a join link go back to it" do
    get join_path(accounts(:acme).join_code)
    code = request_code_for "sam@new.example"

    post session_magic_link_path, params: { code: code }
    assert_redirected_to join_url(accounts(:acme).join_code)
  end

  private
    def request_code_for(email_address)
      post session_path(script_name: ""), params: { email_address: email_address }
      Identity.find_by!(email_address: email_address).magic_links.last.code
    end
end
