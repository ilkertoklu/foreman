require "test_helper"

class Profiles::PhonesControllerTest < ActionDispatch::IntegrationTest
  include WhatsappTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "linking shows a code to send from WhatsApp, then the linked number" do
    get connections_path
    assert_select "#whatsapp", /No number linked yet/

    post profile_phone_path
    assert_redirected_to connections_path(anchor: "whatsapp")
    phone = users(:mike_acme).phone
    follow_redirect!
    assert_select "#whatsapp_link_message", phone.link_message
    assert_select "#whatsapp a[href=?]", "https://wa.me/15550100000?text=#{ERB::Util.url_encode(phone.link_message)}"

    Phone.link(phone.link_code, "15550101234")
    get connections_path
    assert_select "#whatsapp", /\+15550101234 is linked/
    assert_select "#whatsapp_link_message", count: 0
  end

  test "the number is linked from the connections, not the profile" do
    get edit_profile_path
    assert_select "#whatsapp", count: 0
  end

  test "the link can be removed" do
    linked_phone users(:mike_acme)

    delete profile_phone_path
    assert_redirected_to connections_path
    assert_nil users(:mike_acme).reload.phone
  end

  test "without WhatsApp set up the connections don't offer it" do
    stub_env "WHATSAPP_ACCESS_TOKEN" => nil

    get connections_path
    assert_select "#whatsapp", count: 0
    post profile_phone_path
    assert_response :not_found
  end
end
