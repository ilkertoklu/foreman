require "application_system_test_case"

class SelfHostedTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  test "without billing, a new account chats without credits and never hears of them" do
    without_billing do
      with_thinker do
        sign_in_as Identity.create!(email_address: "sam@initech.example")
        visit new_signup_path
        fill_in "Your name", with: "Sam Lee"
        fill_in "Account name", with: "Initech"
        click_on "Create the account"
        click_on "Something else"
        click_on "Skip this and just chat"

        assert_selector "h1", text: "What should we do today, Sam?"
        assert_no_selector ".bar__credit"

        Account.last.update!(web_search_enabled: true)
        visit current_path
        find("#composer_models_trigger").click
        within("#composer_models") do
          click_on "More models"
          find("label", text: "Sample Thinker").click
        end
        click_on "Attach files and more options"
        within("#composer_more") { assert_selector "label.composer__web", text: "Search the web" }
        send_keys :escape
        assert_no_text(/credit|per answer|per search/i)

        stub_replies "Hello, Sam."
        find(REPLY_BOX).send_keys("Hello", :enter)
        assert_selector ".message--user", text: "Hello"
        perform_enqueued_jobs

        visit current_path
        assert_text "Hello, Sam."
        assert_empty Account.last.credit_grants
      end
    end
  end
end
