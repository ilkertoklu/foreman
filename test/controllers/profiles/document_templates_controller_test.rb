require "test_helper"

class Profiles::DocumentTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "a person keeps their own templates" do
    post profile_document_templates_path, params: { file: office_upload(:powerpoint, filename: "My slides.pptx") }

    assert_redirected_to profile_assistant_path(anchor: "templates")
    template = users(:mike_acme).document_templates.sole
    assert template.powerpoint?
    assert_equal users(:mike_acme), template.creator

    follow_redirect!
    assert_match "Saved My slides.pptx", flash[:notice]
    assert_select "section#templates #powerpoint_template_user a", "My slides.pptx"
  end

  test "a file with macros is turned away with the reason" do
    post profile_document_templates_path, params: { file: office_upload(:word, filename: "report.docx", bytes: macro_word_bytes) }

    assert_empty users(:mike_acme).document_templates
    assert_match "contains macros", flash[:alert]
  end

  test "uploading nothing says so" do
    post profile_document_templates_path

    assert_equal "Choose a file.", flash[:alert]
  end

  test "a person removes their own template and no one else's" do
    own = DocumentTemplate.upload(users(:mike_acme), office_upload(:word))
    others = DocumentTemplate.upload(users(:amy_acme), office_upload(:word))

    delete profile_document_template_path(others)
    assert_response :not_found
    assert DocumentTemplate.exists?(others.id)

    delete profile_document_template_path(own)
    assert_redirected_to profile_assistant_path(anchor: "templates")
    assert_not DocumentTemplate.exists?(own.id)
  end
end
