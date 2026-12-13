require "application_system_test_case"

class ModelPickersTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  test "the agent form picks its model with the reply box's logo picker" do
    with_thinker do
      agent = agents(:daily_summary)
      visit edit_agent_path(agent)

      find("#agent_models_trigger").click
      within("#agent_models") do
        assert_selector ".model-logo"
        assert_no_text "Thinking level"
        click_on "More models"
        find("label", text: "Sample Thinker").click
      end
      assert_no_selector "#agent_models", visible: :visible
      assert_selector "#agent_models_trigger[aria-label='Change model: Sample Thinker']", text: "Sample Thinker"

      click_on "Save"
      assert_no_selector ".agent-form"
      assert_equal "fake:fake-thinker", agent.reload.model
    end
  end

  test "the default model is a fold of the models with their logos, saved as one is picked" do
    with_thinker do
      visit profile_assistant_path

      within("#default_model") do
        assert_no_selector "label", text: "Sample Thinker"
        find("summary", text: "Sample Model").click
        assert_selector "summary", text: "2 models"

        within("label", text: "Sample Model") do
          assert_selector ".model-logo"
          assert_text "Default"
        end
        within("label", text: "Sample Thinker") do
          assert_no_text "Default"
          assert_text "per answer"
        end

        find("label", text: "Sample Thinker").click
        assert_selector "summary", text: "Sample Thinker"
        within("label", text: "Sample Thinker") { assert_text "Default" }
        within("label", text: "Sample Model") { assert_no_text "Default" }
      end
      assert_selector "#account_defaults .settings__status", text: "Saved"
      assert_equal "fake:fake-thinker", accounts(:acme).reload.default_model
    end
  end

  test "answering again uses the model picked in the reply box" do
    with_thinker do
      chat = @amy.chats.start("Hello", model: ChatModel.default_for(@amy))
      stub_replies "Hello, how can I help?"
      respond(chat)

      visit chat_path(chat)
      find("#composer_models_trigger").click
      within("#composer_models") do
        click_on "More models"
        find("label", text: "Sample Thinker").click
      end
      within(".message--assistant") { click_on "Answer again" }
      within("#confirm") { click_on "Answer again" }

      assert_selector ".chat-status--responding"
      assert_equal "fake:fake-thinker", chat.reload.chat_model.key
    end
  end
end
