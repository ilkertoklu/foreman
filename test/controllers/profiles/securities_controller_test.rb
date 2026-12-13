require "test_helper"

class Profiles::SecuritiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
    @phone = identities(:mike).sessions.create!(user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", ip_address: "85.1.2.3")
    @laptop = identities(:mike).sessions.create!(user_agent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36 Edg/120.0")
  end

  test "the security page shows the sign-in address and lists the devices signed in, this one marked" do
    get profile_security_path

    assert_select "title", /\ASecurity/
    assert_select "nav[aria-label=Settings] [aria-current=page]", "Security"
    assert_select "#sign_in .settings__row", /Email.*#{Regexp.escape(identities(:mike).email_address)}/m
    assert_select "#sessions .settings__row", 3
    assert_select "##{dom_id(@phone)}", /Safari · iPhone/
    assert_select "##{dom_id(@phone)}", /85\.1\.2\.3/
    assert_select "##{dom_id(@laptop)}", /Edge · Windows/
    assert_select ".settings__flag", "This device"
    assert_select "##{dom_id(@phone)} button", "Sign out"
  end

  test "this device comes first, however long ago it was last used, and the others follow from the most recent" do
    identities(:mike).sessions.where.not(id: [ @phone, @laptop ]).update_all(updated_at: 1.day.ago)
    @phone.update_columns(updated_at: 1.hour.ago)

    get profile_security_path

    assert_equal [ "This device", dom_id(@laptop), dom_id(@phone) ],
      css_select("#sessions > div").map { it.at_css(".settings__flag")&.text || it["id"] }
  end
end
