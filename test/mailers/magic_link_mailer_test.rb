require "test_helper"

class MagicLinkMailerTest < ActionMailer::TestCase
  test "puts the code in the subject" do
    magic_link = identities(:amy).magic_links.create!
    mail = MagicLinkMailer.sign_in_instructions(magic_link)

    assert_equal [ "amy@acme.example" ], mail.to
    assert_equal "Your Foreman sign-in code is #{magic_link.code}", mail.subject
    assert_includes mail.text_part.body.to_s, magic_link.code
  end

  test "heads the mail with the app icon as a PNG, from the app's own address" do
    mail = MagicLinkMailer.sign_in_instructions(identities(:amy).magic_links.create!)

    assert_includes mail.html_part.body.to_s, %(<img src="http://example.com/icon-192.png")
  end
end
