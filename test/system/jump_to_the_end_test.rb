require "application_system_test_case"

class JumpToTheEndTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.create!(model: "fake-model", provider: "fake", title: "A long chat")
    20.times do |n|
      @chat.messages.create!(role: "user", content: "Question #{n}: can you summarize the sales table?")
      @chat.messages.create!(role: "assistant", content: "Answer #{n}: " + "The rows in the table are totaled by month. " * 8)
    end
  end

  test "on a phone under a finger, Jump to the end and the tap around it stay clear of the reply box and what is typed in it" do
    page.current_window.resize_to 390, 844
    page.driver.browser.page.command("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)

    assert_the_jump_clear_of_the_reply_box
  end

  test "on a laptop, Jump to the end stays clear of the reply box" do
    page.current_window.resize_to 1280, 720

    assert_the_jump_clear_of_the_reply_box
  end

  private
    def assert_the_jump_clear_of_the_reply_box
      visit chat_path(@chat)
      assert_eventually("The chat never settled at its end") do
        page.evaluate_script "(s => s.scrollHeight - s.scrollTop - s.clientHeight < 80)(document.querySelector('.chat-scroll'))"
      end
      page.execute_script "document.querySelector('.chat-scroll').scrollTop = 0"
      assert_button "Jump to the end"

      assert_eventually("Jump to the end hangs over the reply box") do
        page.evaluate_script(<<~JS)
          ((jump, reading, box) => jump.top >= reading.top && jump.bottom < box.top &&
            !document.elementFromPoint(jump.left + jump.width / 2, box.top + 1).closest(".chat-jump"))(
            document.querySelector(".chat-jump .btn").getBoundingClientRect(),
            document.querySelector(".chat-scroll").getBoundingClientRect(),
            document.querySelector(".chat-footer .composer").getBoundingClientRect())
        JS
      end
    end
end
