require "test_helper"

class Account::DefaultModelsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model" }, { id: "fake-free", provider: "fake", name: "Free Model", free: true } ]
  end

  test "an owner picks the model new chats start on" do
    sign_in_as identities(:amy)

    patch account_default_model_path, params: { account: { default_model: "fake:fake-free" } }, as: :turbo_stream

    assert_response :success
    assert_turbo_stream action: :update, target: "default_model_summary" do
      assert_select ".settings__row-text", text: "Free Model"
    end
    assert_equal "fake:fake-free", accounts(:acme).reload.default_model
    assert_equal "fake-free", ChatModel.default_for(users(:mike_acme)).id
  end

  test "a model the account can't use isn't taken" do
    sign_in_as identities(:amy)

    patch account_default_model_path, params: { account: { default_model: "fake:fake-unpriced" } }, as: :turbo_stream

    assert_response :unprocessable_content
    assert_turbo_stream action: :replace, target: "default_model_form", status: :unprocessable_content do
      assert_select ".field__error", /Default model/
      assert_select "input[type=radio][value='fake:fake-model'][checked]"
    end
    assert_nil accounts(:acme).reload.default_model
  end

  test "without Turbo the owner returns to the setting and reads whether it was taken" do
    sign_in_as identities(:amy)

    patch account_default_model_path, params: { account: { default_model: "fake:fake-free" } }
    assert_redirected_to profile_assistant_path(anchor: "default_model")
    assert_equal "New chats will start with this model.", flash[:notice]

    patch account_default_model_path, params: { account: { default_model: "fake:fake-unpriced" } }
    assert_redirected_to profile_assistant_path(anchor: "default_model")
    assert_match "Default model", flash[:alert]
    assert_equal "fake:fake-free", accounts(:acme).reload.default_model
  end

  test "a member can't change it" do
    sign_in_as identities(:mike)

    patch account_default_model_path, params: { account: { default_model: "fake:fake-free" } }, as: :turbo_stream

    assert_response :forbidden
    assert_nil accounts(:acme).reload.default_model
  end
end
