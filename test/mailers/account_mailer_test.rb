require "test_helper"

class AccountMailerTest < ActionMailer::TestCase
  test "credits exhausted goes to the owners only" do
    mail = AccountMailer.credits_exhausted(accounts(:acme))

    assert_equal [ "amy@acme.example" ], mail.to
    assert_match "/1000001/billing", mail.text_part.body.to_s
  end

  test "credits running out stop only the paid models; the free one goes on" do
    mail = AccountMailer.credits_exhausted(accounts(:acme))

    assert_match "Chats and agents on a paid model won’t answer until credits are added. The free model keeps working for up to 30 answers a day.", mail.text_part.body.to_s
    assert_match "The free model keeps working for up to 30 answers a day.", mail.html_part.body.to_s
  end
end
