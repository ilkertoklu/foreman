require "test_helper"

class Account::DocumentTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
  end

  test "an owner sets the organization's templates; a member only sees them" do
    sign_in_as identities(:amy)
    post account_document_templates_path, params: { file: office_upload(:word, filename: "Letterhead.docx") }
    assert_redirected_to profile_assistant_path(anchor: "account_defaults")
    assert accounts(:acme).document_templates.sole.word?

    sign_in_as identities(:mike)
    post account_document_templates_path, params: { file: office_upload(:excel) }
    assert_response :forbidden

    get profile_assistant_path
    assert_select "#templates_account #word_template_account a", "Letterhead.docx"
    assert_select "#templates_account form", count: 0
  end

  test "only an owner removes the organization's template" do
    template = DocumentTemplate.upload(accounts(:acme), office_upload(:word))

    sign_in_as identities(:mike)
    delete account_document_template_path(template)
    assert_response :forbidden

    sign_in_as identities(:amy)
    delete account_document_template_path(template)
    assert_redirected_to profile_assistant_path(anchor: "account_defaults")
    assert_not DocumentTemplate.exists?(template.id)
  end

  test "a person's own template is not the organization's to remove" do
    template = DocumentTemplate.upload(users(:mike_acme), office_upload(:word))

    sign_in_as identities(:amy)
    delete account_document_template_path(template)

    assert_response :not_found
    assert DocumentTemplate.exists?(template.id)
  end
end
