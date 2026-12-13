require "test_helper"

class MailDeliveryTest < ActiveJob::TestCase
  BusyServer = Class.new do
    def initialize(*) = nil
    def deliver!(*) = raise(Net::SMTPServerBusy, "452 4.3.1 Insufficient system storage")
  end

  setup do
    ActionMailer::Base.add_delivery_method :busy, BusyServer
    @delivery_method, ActionMailer::Base.delivery_method = ActionMailer::Base.delivery_method, :busy
  end

  teardown { ActionMailer::Base.delivery_method = @delivery_method }

  test "a busy mail server is tried again later instead of losing the login code" do
    job = ActionMailer::MailDeliveryJob.new("MagicLinkMailer", "sign_in_instructions", "deliver_now",
      args: [ identities(:amy).magic_links.create! ])

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      job.perform_now
    end
  end
end
