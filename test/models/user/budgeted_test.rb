require "test_helper"

class User::BudgetedTest < ActiveSupport::TestCase
  setup do
    @mike = users(:mike_acme)
    @account = accounts(:acme)
  end

  test "nobody has a budget until the account sets one" do
    assert_nil @mike.monthly_credit_budget
    assert_not @mike.over_budget?

    @account.update!(member_credit_budget: 50)
    assert_equal 50, @mike.reload.monthly_credit_budget
  end

  test "a person past their budget gets no more answers this month, but free models still work" do
    @account.update!(member_credit_budget: 60)
    stub_replies "Long", cost: 1
    first = @mike.chats.start("Hello", model: ChatModel.default_for(@mike)).tap { respond(it) }
    assert @mike.over_budget?
    assert_equal 100, @mike.credits_spent

    chat = @mike.chats.start("Once more", model: ChatModel.default_for(@mike))
    respond(chat)

    assert chat.reload.failed?
    assert_match "monthly credit limit", chat.reply_error
    assert_match "Billing", chat.reply_error
    assert_equal [ 1, 0 ], [ model_calls(first), model_calls(chat) ]

    assert_not users(:amy_acme).over_budget?
  end

  test "an agent's run spends from its creator's budget" do
    @account.update!(member_credit_budget: 1)
    stub_replies "Long", cost: 1
    respond(agents(:daily_summary).run_later)

    run = agents(:daily_summary).run_later
    respond(run)

    assert run.reload.failed?
    assert_match "monthly credit limit", run.reply_error
  end

  test "last month's spending doesn't count" do
    @account.update!(member_credit_budget: 10)
    @account.credit_charges.create!(user: @mike, amount: 50, created_at: 1.month.ago)

    assert_not @mike.over_budget?
  end

  test "without billing, a spent budget doesn't stop anyone" do
    @account.update!(member_credit_budget: 10)
    @account.credit_charges.create!(user: @mike, amount: 50)

    without_billing { assert_not @mike.over_budget? }
  end
end
