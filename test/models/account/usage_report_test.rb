require "test_helper"

class Account::UsageReportTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:acme)
    @amy, @mike = users(:amy_acme), users(:mike_acme)
  end

  test "an agent's spending is its creator's" do
    respond(agents(:daily_summary).run_later)
    @account.charge_usage

    assert_equal @amy, @account.credit_charges.sole.user
  end

  test "spending by person, biggest first, survives deleted chats" do
    stub_replies "Long", cost: 1
    respond(@mike.chats.start("Hello", model: ChatModel.default_for(@mike)))
    stub_replies "Short", cost: 0.5
    respond(agents(:daily_summary).run_later)
    @account.charge_usage
    @mike.chats.destroy_all

    report = Account::UsageReport.new(@account)

    assert_equal 150, report.total
    assert_equal [ [ @mike, 100, 0 ], [ @amy, 50, 1 ] ], report.by_person.map { [ it.person, it.credits, it.chats ] }
    assert_equal 67, report.share_of(report.by_person.first)
  end

  test "the spending by person is counted once per report" do
    respond(@amy.chats.start("Hello", model: ChatModel.default_for(@amy)))
    @account.charge_usage
    report = Account::UsageReport.new(@account)

    assert_queries_count(3) { ActiveRecord::Base.uncached { 2.times { report.by_person } } }
  end

  test "a month shows only its own spending" do
    respond(@amy.chats.start("Hello", model: ChatModel.default_for(@amy)))
    @account.charge_usage

    last_month = Account::UsageReport.new(@account, month: 1.month.ago)

    assert_equal 0, last_month.total
    assert_empty last_month.by_person
  end
end
