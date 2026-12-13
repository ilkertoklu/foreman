require "application_system_test_case"

class FrontPageTest < ApplicationSystemTestCase
  include BillingHelper, ActionView::Helpers::NumberHelper

  test "the sample decision shows what approving and denying lead to" do
    visit root_path

    within ".home-sample" do
      assert_text "It’s waiting for your decision before it changes anything."
      assert_text "Try it: approve or deny."
      assert_no_text "Approved."

      find("label", text: "Approve").click
      assert_text "Approved. 500 credits were added to the account."
      assert_text "You made your decision."
      assert_no_text "It’s waiting for your decision before it changes anything."
      assert_no_text "Try it: approve or deny."

      find("label", text: "Deny").click
      assert_text "Denied. The agent didn’t change anything."
      assert_no_text "Approved."
    end
  end

  test "choosing an area turns the sheet to its recipes" do
    visit root_path

    within ".home-areas" do
      assert_selector ".home-brief", count: 1
      assert_selector ".home-brief h3", text: Agent::Recipe::CATEGORIES.fetch("software").name

      find(".home-area__thumb:has(input[value=finance])").click
      assert_selector ".home-brief", count: 1
      assert_selector ".home-brief h3", text: Agent::Recipe::CATEGORIES.fetch("finance").name
      assert_link Agent::Recipe.find("expense_receipts").name, href: new_signup_path(recipe: "expense_receipts")
    end
  end

  test "the areas and the plans can be chosen from the keyboard" do
    visit root_path

    find("input[name=home_area][value=software]", visible: :all).send_keys :right
    assert_selector ".home-brief h3", count: 1, text: Agent::Recipe.categories.second.name

    find("input[name=home_plan][value=#{Plan.all.first.key}]").send_keys :down
    assert_selector ".plan__figure", count: 1, text: dollars(Plan.all.second.price_cents_per_seat)
  end

  test "choosing a plan shows its price beside the list" do
    visit root_path
    first, last = Plan.all.first, Plan.all.last

    within ".home-pricing__plans" do
      assert_selector ".plan__figure", count: 1, text: dollars(first.price_cents_per_seat)

      find(".plan__row:has(input[value=#{last.key}])").click
      assert_selector ".plan__figure", count: 1, text: dollars(last.price_cents_per_seat)
    end
  end

  test "the front page stays inside the screen from a small phone to a wide desk" do
    [ 320, 390, 768, 1024, 1440, 2560 ].each do |width|
      visit_front_page(width:)

      assert_no_horizontal_scroll
    end
  end

  test "with the browser's text twice as large the front page stays inside a phone's width" do
    visit_front_page width: 320, text_size: 32

    assert_no_horizontal_scroll
  end

  test "with the browser's text twice as large no word of a title breaks across lines on a phone" do
    [ 320, 390 ].each do |width|
      visit_front_page width:, text_size: 32

      assert_eventually("At #{width}px a word of a title breaks across lines") { words_broken_across_lines_in_titles.empty? }
    end
  end

  private
    def words_broken_across_lines_in_titles
      page.evaluate_script(<<~JS)
        [ ...document.querySelectorAll(".home-display, .home-heading, .home-subheading") ].flatMap(title => {
          const words = [], walker = document.createTreeWalker(title, NodeFilter.SHOW_TEXT)
          while (walker.nextNode()) {
            for (const word of walker.currentNode.textContent.matchAll(/\\S+/g)) {
              const range = document.createRange()
              range.setStart(walker.currentNode, word.index)
              range.setEnd(walker.currentNode, word.index + word[0].length)
              if (new Set([ ...range.getClientRects() ].map(line => Math.round(line.top))).size > 1) words.push(word[0])
            }
          }
          return words
        })
      JS
    end

    def visit_front_page(width:, text_size: 16)
      page.current_window.resize_to width, 844
      use_browser_text_size text_size
      visit root_path
      page.evaluate_async_script("document.fonts.ready.then(arguments[0])")
    end
end
