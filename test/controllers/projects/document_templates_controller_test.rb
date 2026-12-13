require "test_helper"

class Projects::DocumentTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @project = projects(:budget)
  end

  test "a project's creator sets its templates and comes back to them" do
    sign_in_as identities(:mike)
    post project_document_templates_path(@project), params: { file: office_upload(:excel, filename: "Budget.xlsx") }

    assert_redirected_to project_instructions_path(@project, anchor: "templates")
    assert @project.document_templates.sole.excel?

    follow_redirect!
    assert_select "#templates #excel_template_project a", "Budget.xlsx"
  end

  test "a person who can't see a project can't set its templates" do
    sign_in_as identities(:zoe)
    within_account accounts(:globex)

    post project_document_templates_path(@project), params: { file: office_upload(:excel) }

    assert_response :not_found
  end

  test "a removal on a project comes back to that project's page" do
    template = DocumentTemplate.upload(@project, office_upload(:word))
    sign_in_as identities(:mike)

    delete project_document_template_path(@project, template)

    assert_redirected_to project_instructions_path(@project, anchor: "templates")
    assert_not DocumentTemplate.exists?(template.id)
  end

  test "the account's project sets and removes the account's templates, by its owners only" do
    hq = projects(:acme_hq)

    sign_in_as identities(:mike)
    post project_document_templates_path(hq), params: { file: office_upload(:word) }
    assert_response :forbidden

    sign_in_as identities(:amy)
    post project_document_templates_path(hq), params: { file: office_upload(:word) }
    assert_redirected_to project_instructions_path(hq, anchor: "templates")
    template = accounts(:acme).document_templates.sole

    delete project_document_template_path(hq, template)
    assert_redirected_to project_instructions_path(hq, anchor: "templates")
    assert_not DocumentTemplate.exists?(template.id)
  end

  test "a person's own template is not removed through a project" do
    template = DocumentTemplate.upload(users(:mike_acme), office_upload(:word))
    sign_in_as identities(:mike)

    delete project_document_template_path(@project, template)

    assert_response :not_found
    assert DocumentTemplate.exists?(template.id)
  end
end
