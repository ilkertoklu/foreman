require "test_helper"

class Agent::InboundMailTest < ActiveSupport::TestCase
  test "the agent is the one whose address is among the recipients, whatever the case of its token" do
    agent = agents(:invoices)
    agent.update!(token: "InvoicesToken0000000000000000003")

    assert_equal agent, inbound(to: [ "accounting@customer.example", agent.email_address.downcase ]).agent
    assert_equal agent, inbound(to: agent.email_address.upcase).agent
  end

  test "no agent for an unknown address or one that doesn't take email" do
    assert_nil inbound(to: "agent-missing@#{Rails.configuration.x.inbound_email_domain}").agent
    assert_nil inbound(to: agents(:github_triage).email_address).agent
  end

  test "running the agent posts the mail as one message and returns the run" do
    run = inbound(to: agents(:invoices).email_address, subject: "October invoice", body: "Total $12,500.").run_agent

    assert_equal agents(:invoices), run.agent
    assert run.triggered_by_email?
    assert_match "Subject: October invoice\nDate: ", run.messages.sole.content
    assert_match "Total $12,500.", run.messages.sole.content
  end

  test "without a model nothing runs and the attachments aren't kept" do
    Rails.configuration.x.chat_models = []
    mail = Mail.new(to: agents(:invoices).email_address, from: "accounting@supplier.example", subject: "Invoice")
    mail.attachments["invoice.pdf"] = file_fixture("invoice.pdf").binread

    assert_no_difference -> { ActiveStorage::Blob.count } do
      assert_nil Agent::InboundMail.new(mail).run_agent
    end
  end

  private
    def inbound(to:, subject: "x", body: "y")
      Agent::InboundMail.new(Mail.new(to: to, from: "accounting@supplier.example", subject: subject, body: body))
    end
end
