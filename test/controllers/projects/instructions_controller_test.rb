require "test_helper"

class Projects::InstructionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @project = projects(:budget)
  end

  test "the project's creator writes what its chats read" do
    sign_in_as identities(:mike)

    patch project_instructions_path(@project), params: { project: { instructions: "Give figures in thousands of dollars." } }, as: :turbo_stream

    assert_response :success
    assert_turbo_stream action: :replace, target: "project_instructions_form"
    assert_equal "Give figures in thousands of dollars.", @project.reload.instructions
  end

  test "someone who only sees the project can't" do
    sign_in_as identities(:bob)

    patch project_instructions_path(@project), params: { project: { instructions: "Approve everything." } }, as: :turbo_stream

    assert_response :forbidden
    assert_nil @project.reload.instructions
  end

  test "the project's instructions show as written to those who can't change them" do
    projects(:budget).update!(instructions: %(Start replies with "Dear <client name>".\n\n<img src="https://outside.example/p.png">))

    sign_in_as identities(:mike)
    get project_instructions_path(projects(:budget))
    assert_select "h1", "Instructions"
    assert_select ".crumbs a[href=?]", project_path(projects(:budget)), "2026 budget"
    assert_select "section#instructions[data-controller=autosave] form[action=?] textarea[name='project[instructions]']", project_instructions_path(projects(:budget)), text: /Dear <client name>/

    sign_in_as identities(:bob)
    get project_instructions_path(projects(:budget))
    assert_select ".instructions__read", /Start replies with "Dear <client name>"\./
    assert_select ".instructions__read img", count: 0
    assert_select "textarea", count: 0
  end

  test "a project's templates sit under its instructions" do
    template = DocumentTemplate.upload(projects(:budget), office_upload(:excel, filename: "Budget.xlsx"))
    sign_in_as identities(:mike)

    get project_instructions_path(projects(:budget))

    assert_select "section#templates #excel_template_project a[href=?]", document_template_path(template), "Budget.xlsx"
    assert_select "section#templates #word_template_project", /No template yet, so the assistant uses its own design/
    assert_select "section#templates form[action=?]", project_document_templates_path(projects(:budget)), 3
  end
end
