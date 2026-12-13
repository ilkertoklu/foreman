require "test_helper"

class MagicLinkTest < ActiveSupport::TestCase
  setup do
    freeze_time
    @magic_link = identities(:amy).magic_links.create!
  end

  test "gets a six digit code that expires" do
    assert_match(/\A\d{6}\z/, @magic_link.code)
    assert_equal MagicLink::EXPIRATION_TIME.from_now, @magic_link.expires_at
  end

  test "is consumed once" do
    assert_equal @magic_link, MagicLink.consume(@magic_link.code)
    assert_nil MagicLink.consume(@magic_link.code)
  end

  test "accepts a code typed with spaces" do
    code = @magic_link.code
    assert_equal @magic_link, MagicLink.consume("#{code[0, 3]} #{code[3..]}")
  end

  test "can't be consumed after it expires" do
    travel MagicLink::EXPIRATION_TIME + 1.second do
      assert_nil MagicLink.consume(@magic_link.code)
    end
  end

  test "cleanup removes expired codes only" do
    identities(:mike).magic_links.create!(expires_at: 1.minute.ago)

    assert_difference -> { MagicLink.count }, -1 do
      MagicLink.cleanup
    end
    assert MagicLink.exists?(@magic_link.id)
  end
end
