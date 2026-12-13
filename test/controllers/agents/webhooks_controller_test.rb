require "test_helper"

class Agents::WebhooksControllerTest < ActionDispatch::IntegrationTest
  test "a webhook runs the agent with the request body" do
    assert_difference -> { agents(:github_triage).runs.count }, 1 do
      post agent_webhook_path(agents(:github_triage).token), params: { action: "opened", issue: { title: "Sign-in error" } }.to_json,
        headers: { "Content-Type" => "application/json" }
    end

    assert_response :accepted
    assert_match %("title": "Sign-in error"), agents(:github_triage).runs.first.messages.sole.content
  end

  test "a form-encoded webhook, GitHub's default, arrives as readable JSON" do
    post agent_webhook_path(agents(:github_triage).token),
      params: { payload: { action: "opened", issue: { title: "Sign-in error" } }.to_json }

    assert_response :accepted
    content = agents(:github_triage).runs.first.messages.sole.content
    assert_match %("title": "Sign-in error"), content
    assert_no_match "%7B", content
  end

  test "other form posts arrive as JSON, uploads with their contents" do
    post agent_webhook_path(agents(:github_triage).token), params: { issue: { title: "Sign-in error", label: "bug" } }
    content = agents(:github_triage).runs.first.messages.sole.content
    assert_match %("title": "Sign-in error"), content
    assert_match %("issue": {), content

    file = Rack::Test::UploadedFile.new(StringIO.new("Invoice no: 2026-118"), "text/plain", original_filename: "invoice.txt")
    post agent_webhook_path(agents(:github_triage).token), params: { file: file }
    assert_match "Invoice no: 2026-118", agents(:github_triage).runs.first.messages.sole.content
  end

  test "an oversized body is refused before it's read" do
    assert_no_difference -> { Chat.count } do
      post agent_webhook_path(agents(:github_triage).token), params: "x" * (5.megabytes + 1),
        headers: { "Content-Type" => "text/plain" }
    end
    assert_response :content_too_large
  end

  test "unknown, paused and non-webhook agents are not found" do
    post agent_webhook_path("nope")
    assert_response :not_found

    post agent_webhook_path(agents(:daily_summary).token)
    assert_response :not_found

    agents(:github_triage).create_pause!
    post agent_webhook_path(agents(:github_triage).token)
    assert_response :not_found
  end

  test "a flood of webhooks is refused past thirty a minute" do
    30.times { post agent_webhook_path(agents(:github_triage).token) }

    assert_no_difference -> { Chat.count } do
      post agent_webhook_path(agents(:github_triage).token)
    end
    assert_response :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end

  test "nothing a webhook sends is logged" do
    post agent_webhook_path(agents(:github_triage).token), params: { customer: { name: "Amy Young", phone: "01001234567" } }.to_json,
      headers: { "Content-Type" => "application/json" }

    assert_equal({ "customer" => "[FILTERED]", "token" => "[FILTERED]" }, request.filtered_parameters.except("controller", "action"))
  end

  test "a scheduled agent that also accepts its addresses runs from a webhook, one that doesn't is not found" do
    agent = agents(:daily_summary)

    post agent_webhook_path(agent.token), params: { x: 1 }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :not_found

    agent.update!(accepts_addresses: true)
    post agent_webhook_path(agent.token), params: { x: 1 }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :accepted
    assert agent.runs.first.triggered_by_webhook?
  end
end
