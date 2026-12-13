require "test_helper"

class Users::InvitationsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "an owner invites people by email, each getting the join link" do
    sign_in_as identities(:amy)

    assert_emails 2 do
      perform_enqueued_jobs do
        post users_invitations_path, params: { email_addresses: "Sam@Newco.example, mike@acme.example, broken" }
      end
    end

    mail = ActionMailer::Base.deliveries.find { it.to == [ "sam@newco.example" ] }
    assert_equal "Amy Young invited you to Acme on Foreman", mail.subject
    assert_match "/join/#{accounts(:acme).join_code}", mail.text_part.body.to_s
    assert Identity.exists?(email_address: "sam@newco.example")
    assert_match "sam@newco.example", flash[:notice]
  end

  test "members can't invite" do
    sign_in_as identities(:mike)

    post users_invitations_path, params: { email_addresses: "x@y.example" }

    assert_response :forbidden
  end
end
