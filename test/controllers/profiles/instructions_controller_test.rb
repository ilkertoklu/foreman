require "test_helper"

class Profiles::InstructionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "a person's instructions save themselves, within the limit" do
    patch profile_instructions_path, params: { user: { instructions: "I'm a sales manager. Keep it short." } }, as: :turbo_stream
    assert_response :success
    assert_equal "I'm a sales manager. Keep it short.", users(:mike_acme).reload.instructions

    patch profile_instructions_path, params: { user: { instructions: "a" * (User::MAX_INSTRUCTIONS + 1) } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "user_instructions_form", status: :unprocessable_content do
      assert_select "textarea#user_instructions[aria-invalid=true][aria-describedby~=user_instructions_error]"
      assert_select "#user_instructions_error", /Instructions/
    end
    assert_equal "I'm a sales manager. Keep it short.", users(:mike_acme).reload.instructions
  end

  test "line breaks count once, as the page's counter counts them" do
    lines = Array.new(60) { "a" * 65 }

    patch profile_instructions_path, params: { user: { instructions: lines.join("\r\n") } }, as: :turbo_stream

    assert_response :success
    assert_equal lines.join("\n"), users(:mike_acme).reload.instructions
  end

  test "without JavaScript the page comes back to the instructions" do
    patch profile_instructions_path, params: { user: { instructions: "Keep it short." } }

    assert_redirected_to profile_assistant_path(anchor: "instructions")
  end
end
