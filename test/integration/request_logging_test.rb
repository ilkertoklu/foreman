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
end
