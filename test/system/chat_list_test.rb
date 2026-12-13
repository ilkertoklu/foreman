require "application_system_test_case"

class ChatListTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    page.current_window.resize_to 390, 844
  end

  test "on a phone a row keeps its time whole beside Archive and Delete, however long its project's name" do
    travel_to Time.current.noon
    project = accounts(:acme).projects.create!(creator: users(:amy_acme), name: "Customer experience and support operations team")
    users(:amy_acme).chats.create!(model: "fake-model", provider: "fake", title: "Summarize the complaints", project: project, updated_at: 3.hours.ago)

    visit chats_path
    within(".chats__row", text: "Summarize the complaints") do
      assert_button "Archive"
      assert_button "Delete"
      assert_selector ".chats__credit time", text: "3h"
    end

    assert_eventually("The row cuts its time") do
      page.evaluate_script(<<~JS)
        ((time, credit) => time.left >= credit.left && time.right <= credit.right + 0.5)(
          document.querySelector(".chats__credit time").getBoundingClientRect(), document.querySelector(".chats__credit").getBoundingClientRect())
      JS
    end
    assert_no_horizontal_scroll
  end
end
