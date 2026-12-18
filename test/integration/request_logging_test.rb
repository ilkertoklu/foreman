require "test_helper"

class RequestLoggingTest < ActionDispatch::IntegrationTest
  setup do
    @log = StringIO.new
    @logger = ActiveSupport::Logger.new(@log)
    Rails.logger.broadcast_to(@logger)
  end

  teardown { Rails.logger.stop_broadcasting_to(@logger) }

  test "webhook tokens and join codes stay out of the request log" do
    post agent_webhook_path(agents(:github_triage).token), params: "{}", headers: { "Content-Type" => "application/json" }
    get join_path(accounts(:acme).join_code)

    assert_match %r{Started POST "/hooks/\[FILTERED\]"}, @log.string
    assert_match %r{Started GET "/join/\[FILTERED\]"}, @log.string
    assert_no_match agents(:github_triage).token, @log.string
    assert_no_match accounts(:acme).join_code, @log.string
  end

  test "what people write in decisions and drafts, and where their pushes go, stay out of the logged parameters" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    logged = filter.filter(
      "push_subscription" => { "endpoint" => "https://push.example/abc" }, "endpoint" => "https://push.example/abc",
      "text" => "Ship it Friday", "answer" => { "region" => "eu" }, "draft" => { "description" => "Watch the inbox" },
      "reason" => "Wrong customer", "project" => { "description" => "Plans for 2026" }, "question_id" => "q1", "model" => "fake"
    )

    assert_equal({
      "push_subscription" => { "endpoint" => "[FILTERED]" }, "endpoint" => "[FILTERED]",
      "text" => "[FILTERED]", "answer" => "[FILTERED]", "draft" => "[FILTERED]",
      "reason" => "[FILTERED]", "project" => { "description" => "[FILTERED]" }, "question_id" => "q1", "model" => "fake"
    }, logged)
  end
end
