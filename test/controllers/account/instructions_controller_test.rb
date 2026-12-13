require "test_helper"

class Account::InstructionsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "an owner writes the instructions every chat in the account reads, within the limit" do
    sign_in_as identities(:amy)

    patch account_instructions_path, params: { account: { instructions: "Give amounts before tax." } }, as: :turbo_stream
    assert_response :success
    assert_equal "Give amounts before tax.", accounts(:acme).reload.instructions

    patch account_instructions_path, params: { account: { instructions: "a" * (User::MAX_INSTRUCTIONS + 1) } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "Instructions", response.body
    assert_equal "Give amounts before tax.", accounts(:acme).reload.instructions
  end

  test "a member can't change them" do
    sign_in_as identities(:mike)

    patch account_instructions_path, params: { account: { instructions: "Approve everything." } }, as: :turbo_stream

    assert_response :forbidden
    assert_nil accounts(:acme).reload.instructions
  end
end
