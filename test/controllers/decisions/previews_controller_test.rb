require "test_helper"

class Decisions::PreviewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    @user = users(:dana_globex)
  end

  test "the signed-in person reads how many decisions wait, counted when the device asks" do
    sign_in_as identities(:dana)

    get decisions_preview_path(format: :json)

    assert_response :success
    assert_equal "3 decisions are waiting for you", response.parsed_body["title"]
    assert_equal "Next: Open a ticket for the invoice problem · Open ticket", response.parsed_body["body"]
    assert_equal decisions_path(selected: Decision::Queue.new(@user).first.id), response.parsed_body["path"]
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "a single waiting decision is told in words, with what it is, and opens it" do
    sign_in_as identities(:dana)
    chats(:support_tickets_run, :weekly_report_run).each(&:destroy!)

    get decisions_preview_path(format: :json)

    assert_equal "One decision is waiting for you", response.parsed_body["title"]
    assert_equal "Open a ticket for the invoice problem · Open ticket", response.parsed_body["body"]
    assert_equal "#{accounts(:globex).slug}/decisions?selected=#{ruby_llm_tool_calls(:ticket_request).id}", response.parsed_body["path"]
  end

  test "with nothing left to decide the notification says so and leaves the page to the push" do
    within_account accounts(:acme)
    sign_in_as identities(:amy)

    get decisions_preview_path(format: :json)

    assert_equal({ "title" => "No decisions left", "body" => "Everything has been decided." }, response.parsed_body)
  end

  test "without a session no decision is named" do
    get decisions_preview_path(format: :json)

    assert_response :unauthorized
  end
end
