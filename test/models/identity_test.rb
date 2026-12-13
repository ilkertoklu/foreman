require "test_helper"

class IdentityTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test "sends a magic link by email" do
    assert_enqueued_emails 1 do
      assert identities(:amy).send_magic_link.for_sign_in?
    end
  end

  test "a code replaced before its mail goes out isn't mailed" do
    identities(:amy).send_magic_link
    identities(:amy).send_magic_link

    assert_emails(1) { perform_enqueued_jobs }
  end

  test "it resumes the account it was last in, or its only account" do
    amy = identities(:amy)
    beta = Account.create_with_owner(name: "Beta", owner_identity: amy, owner_name: "Amy Young")

    assert_equal beta.users.sole, amy.membership_to_resume(beta.external_id.to_s)
    assert_equal users(:amy_acme), amy.membership_to_resume(accounts(:acme).external_id)
    assert_nil amy.membership_to_resume(accounts(:globex).external_id)
    assert_nil amy.membership_to_resume(nil)
    assert_equal users(:mike_acme), identities(:mike).membership_to_resume(nil)
  end
end
