require "test_helper"

class ErrorReportingTest < ActiveSupport::TestCase
  test "handled errors reach the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)

    Rails.error.handle { raise "gateway down" }

    assert_match "RuntimeError: gateway down", log.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end
