require "test_helper"

class DocumentTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
  end

  test "a template downloads for those who see it and no one else" do
    template = DocumentTemplate.upload(users(:amy_acme), office_upload(:word, filename: "Amy.docx"))

    sign_in_as identities(:amy)
    get profile_assistant_path
    assert_select "a[href=?][data-turbo=false]", document_template_path(template), "Amy.docx"

    get document_template_path(template)
    assert_response :success
    assert_equal "attachment", response.headers["Content-Disposition"].split(";").first

    sign_in_as identities(:mike)
    get document_template_path(template)
    assert_response :not_found
  end
end
