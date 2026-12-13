require "test_helper"

class Profiles::SessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
    @phone = identities(:mike).sessions.create!(user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", ip_address: "85.1.2.3")
    @laptop = identities(:mike).sessions.create!(user_agent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36 Edg/120.0")
  end

  test "signing out one device, or all the others" do
    delete profile_session_path(@phone)
    assert_redirected_to profile_security_path
    assert_not Session.exists?(@phone.id)
    assert Session.exists?(@laptop.id)

    delete profile_other_sessions_path
    assert_redirected_to profile_security_path
    assert_equal 1, identities(:mike).sessions.count

    get profile_security_path
    assert_response :success
  end

  test "this device's session and other people's can't be closed here" do
    other = identities(:amy).sessions.create!

    delete profile_session_path(Current.session || identities(:mike).sessions.order(:id).first)
    assert_response :not_found
    delete profile_session_path(other)
    assert_response :not_found
    assert Session.exists?(other.id)
  end
end
