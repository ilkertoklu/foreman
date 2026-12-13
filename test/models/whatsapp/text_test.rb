require "test_helper"

class Whatsapp::TextTest < ActiveSupport::TestCase
  test "markdown turns into WhatsApp's own marks" do
    text = Whatsapp::Text.new("## Summary\n\nTotal **$1,250**, *estimated*.\n\n- [Invoice](https://example.com/f/1)\n- https://example.com\n\n---\n\nThe end.")

    assert_equal [ "*Summary*\n\nTotal *$1,250*, _estimated_.\n\n- Invoice (https://example.com/f/1)\n- https://example.com\n\nThe end." ], text.messages
  end

  test "list items keep their stars" do
    assert_equal [ "* one\n* two" ], Whatsapp::Text.new("* one\n* two").messages
  end

  test "a long answer goes in several messages split between paragraphs, and past three it's cut" do
    paragraph = "a" * 3000
    text = Whatsapp::Text.new(([ paragraph ] * 3).join("\n\n"))
    assert_equal [ paragraph ] * 3, text.messages
    assert_not text.cut?

    text = Whatsapp::Text.new(([ paragraph ] * 4).join("\n\n"))
    assert text.cut?
    messages = text.messages(ending: "More: https://foreman.example/1")
    assert_equal 3, messages.size
    assert messages.all? { it.length <= Whatsapp::Text::LIMIT }
    assert messages.last.end_with?("\n\nMore: https://foreman.example/1")
  end

  test "a paragraph longer than a message is split by length, and the ending makes room for itself" do
    messages = Whatsapp::Text.new("b" * 5000).messages(ending: "Link")

    assert_equal [ Whatsapp::Text::LIMIT, 904 + "\n\nLink".length ], messages.map(&:length)
    messages = Whatsapp::Text.new("c" * Whatsapp::Text::LIMIT).messages(ending: "Link")
    assert_equal Whatsapp::Text::LIMIT, messages.sole.length
    assert_match(/c…\n\nLink\z/, messages.sole)
  end

  test "an empty answer sends only the ending" do
    assert_equal [], Whatsapp::Text.new("").messages
    assert_equal [ "Link" ], Whatsapp::Text.new(nil).messages(ending: "Link")
  end
end
