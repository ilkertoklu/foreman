require "test_helper"

class Profiles::AssistantsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "the page runs from the person's own instructions and templates to what the account sets for everyone" do
    accounts(:acme).update!(instructions: "Give amounts before tax.")
    sign_in_as identities(:amy)

    get profile_assistant_path

    assert_select "title", /\AAssistant/
    assert_select "nav[aria-label=Settings] [aria-current=page]", "Assistant"
    assert_equal %w[ instructions memories templates account_defaults ], css_select("main > section").map { it["id"] }
    assert_select "section#instructions[data-controller=autosave] form[action=?][data-autosave-target=form] textarea[name='user[instructions]'][maxlength=?]", profile_instructions_path, User::MAX_INSTRUCTIONS.to_s
    assert_select "#instructions a[href=?]", projects_path
    assert_select "section#account_defaults[data-controller=autosave]" do
      assert_select ".settings__lede", /You can change them because you own the account/
      assert_select "details#instructions_account summary", /Account instructions.*Give amounts before tax\./m
      assert_select "details#instructions_account form[action=?][data-autosave-target=form] textarea[name='account[instructions]']", account_instructions_path, text: "Give amounts before tax."
      assert_select "details#templates_account summary .settings__fold-more", "0 / 3"
      assert_select "form#permission_limit[action=?][data-autosave-target=form] select[name='account[allow_everything_enabled]'] option", account_path, 2
    end
    assert_select "main input[type=submit]", count: 0
  end

  test "a member sees what the account sets but can't change it" do
    accounts(:acme).update!(instructions: "Give amounts before tax.", allow_everything_enabled: false)
    sign_in_as identities(:mike)

    get profile_assistant_path

    assert_select "#account_defaults[data-controller=autosave]", count: 0
    assert_select "#account_defaults .settings__lede", /Account owners can change them/
    assert_select "#instructions_account .instructions__read", "Give amounts before tax."
    assert_select "textarea[name='account[instructions]']", count: 0
    assert_select "textarea[name='user[instructions]']"
    assert_select "#default_model .settings__row-text", /Sample Model.*chosen by the account owners/
    assert_select "#default_model input[type=radio]", count: 0
    assert_select "#permission_limit select", count: 0
    assert_select "#permission_limit .settings__row-text", /Allow edits/
  end

  test "without billing, the default model rows name no credits or free-model limits" do
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", default: true }, { id: "fake-free", provider: "fake", name: "Free Model", free: true } ]

    sign_in_as identities(:amy)
    without_billing { get profile_assistant_path }
    assert_select "#default_model", text: /credit/i, count: 0

    accounts(:acme).update_column(:default_model, "fake:fake-free")
    sign_in_as identities(:mike)
    without_billing { get profile_assistant_path }
    assert_select "#default_model .settings__row-text", /Free Model · Open-source model · chosen by the account owners/
    assert_select "#default_model", text: /credit|a day/i, count: 0
  end

  test "what the assistant remembered sits under the instructions, to download or forget" do
    user = users(:mike_acme)
    chat = user.chats.start("Budget", model: ChatModel.default_for(user)).tap { it.update!(title: "Budget questions") }
    user.memories.create!(content: "Finance manager.", chat: chat)
    sign_in_as identities(:mike)

    get profile_assistant_path

    assert_select "#memories .settings__row", /Finance manager\./
    assert_select "#memories a[href=?]", chat_path(chat), "Budget questions"
    assert_select "#memories form[action=?]", profile_all_memories_path
    assert_select "#memories .settings__count", "1 / #{Memory::LIMIT_PER_USER}"
  end

  test "an empty memory says how it fills" do
    sign_in_as identities(:mike)

    get profile_assistant_path

    assert_select "#memories", /Nothing remembered yet/
    assert_select "#memories form[action=?]", profile_all_memories_path, count: 0
  end

  test "each kind of template is a row, the person's under their templates and the account's folded under it" do
    template = DocumentTemplate.upload(accounts(:acme), office_upload(:word, filename: "Letterhead.docx"))
    sign_in_as identities(:mike)

    get profile_assistant_path

    assert_select "#templates_account #word_template_account a[href=?][data-turbo=false]", document_template_path(template), "Letterhead.docx"
    assert_select "#templates_account summary .settings__fold-more", "1 / 3"
    assert_select "#templates_account form", count: 0
    assert_select "section#templates .settings__row", 3
    assert_select "section#templates #powerpoint_template_user form[action=?][data-controller=auto-submit]", profile_document_templates_path do
      assert_select "input[type=file][name=file][accept='.pptx,.potx']"
    end
  end

  test "the templates say no files are made while the account keeps code off" do
    sign_in_as identities(:mike)

    get profile_assistant_path
    assert_select "section#templates", text: /Running code is off/, count: 0

    accounts(:acme).update!(code_execution_enabled: false)
    get profile_assistant_path
    assert_select "section#templates", /Running code is off for the account, so the assistant can’t make files right now/
  end

  test "an owner picks the default model from a fold of logo rows" do
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", default: true }, { id: "fake-free", provider: "fake", name: "Free Model", free: true } ]
    accounts(:acme).update_column(:default_model, "fake:fake-free")
    sign_in_as identities(:amy)

    get profile_assistant_path

    assert_select "section#account_defaults[data-controller=autosave] details#default_model.settings__fold:not([open])" do
      assert_select "summary#default_model_summary", /Default model.*Free Model.*2 models/m do
        assert_select ".integration-logo .model-logo"
      end
      assert_select "form[action=?][data-autosave-target=form] [role=radiogroup][aria-label='Default model']", account_default_model_path do
        assert_select "label.settings__row--choice", 2
        assert_select "label.settings__row--choice .integration-logo .model-logo", 2
        assert_select "input[type=radio][name='account[default_model]'][value='fake:fake-free'][checked]"
        assert_select "label:first-child", /Sample Model.*Recommended.*≈ 0\.25 credits/m
        assert_select "label:last-child", /Free Model.*Default/m
        assert_select "label:last-child", text: /Recommended/, count: 0
      end
      assert_select "#default_models_trigger", count: 0
    end
  end
end
