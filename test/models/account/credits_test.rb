require "test_helper"

class Account::CreditsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  setup do
    @account = accounts(:acme)
    @user = users(:amy_acme)
  end

  test "new accounts get trial credits" do
    account = Account.create_with_owner(name: "Initech", owner_identity: Identity.create!(email_address: "sam@new.example"), owner_name: "Sam")

    assert_equal Plan::TRIAL_CREDITS, account.credit_balance
    assert account.credit_grants.sole.trial?
  end

  test "the trial is once per person" do
    sam = Identity.create!(email_address: "sam@new.example")
    first = Account.create_with_owner(name: "Initech", owner_identity: sam, owner_name: "Sam")
    second = Account.create_with_owner(name: "Initech 2", owner_identity: sam, owner_name: "Sam")

    assert_equal Plan::TRIAL_CREDITS, first.credit_balance
    assert_equal 0, second.credit_balance
  end

  test "a plus address shares its inbox's trial" do
    Account.create_with_owner(name: "Initech", owner_identity: Identity.create!(email_address: "sam@new.example"), owner_name: "Sam")
    second = Account.create_with_owner(name: "Initech 2", owner_identity: Identity.create!(email_address: "sam+2@new.example"), owner_name: "Sam")
    other = Account.create_with_owner(name: "Hooli", owner_identity: Identity.create!(email_address: "samantha@new.example"), owner_name: "Samantha")

    assert_equal 0, second.credit_balance
    assert_equal Plan::TRIAL_CREDITS, other.credit_balance
  end

  test "deleting the account doesn't bring the trial back" do
    sam = Identity.create!(email_address: "sam@new.example")
    Account.create_with_owner(name: "Initech", owner_identity: sam, owner_name: "Sam").destroy!

    assert_equal 0, Account.create_with_owner(name: "Initech 2", owner_identity: sam, owner_name: "Sam").credit_balance
  end

  test "answers are charged once, at one credit per US cent" do
    stub_replies "A long answer", cost: 1

    assert_difference -> { @account.credit_balance }, -100 do
      respond(@user.chats.start("Hello", model: ChatModel.default_for(@user)))
      @account.charge_usage
    end
    assert_equal 100, @account.credit_charges.sole.amount
  end

  test "charging leaves RubyLLM's usage rows as it wrote them" do
    usage = RubyLLM::ActiveRecord::Usage.create!(owner: @account, model: "fake-model", provider: "fake", operation: "chat", status: "succeeded", total_cost: 0.01)
    written = usage.reload.attributes

    @account.charge_usage
    @account.charge_usage

    assert_equal written, usage.reload.attributes
    assert_equal 1, @account.credit_charges.sole.amount
  end

  test "web searches are charged at their provider's price on top of the tokens" do
    stub_replies reply_with("Today's rate", searches: 3, cost: 0)

    respond(@user.chats.start("What's the euro worth in dollars?", model: ChatModel.default_for(@user)))
    @account.charge_usage

    assert_equal 3, @account.credit_charges.sole.amount
  end

  test "deleting a charged chat keeps the charge" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    respond(chat)

    assert_nothing_raised { chat.destroy! }
    assert_nil @account.credit_charges.sole.chat_id

    stub_replies "x", cost: 1
    assert_difference -> { @account.credit_balance }, -100, "charges without a usage must not hide new usage" do
      respond(@user.chats.start("New", model: ChatModel.default_for(@user)))
    end
  end

  test "removing a member with charged chats works" do
    respond(users(:mike_acme).chats.start("Hello", model: ChatModel.default_for(users(:mike_acme))))

    assert_nothing_raised { users(:mike_acme).destroy! }
  end

  test "credits that expire first are spent first" do
    @account.credit_grants.delete_all
    later = @account.grant_credits 100, source: :top_up, expires_at: 1.year.from_now
    sooner = @account.grant_credits 100, source: :plan, expires_at: 1.week.from_now
    stub_replies "x", cost: 1.5

    respond(@user.chats.start("Hello", model: ChatModel.default_for(@user)))

    assert_equal 0, sooner.reload.remaining
    assert_equal 50, later.reload.remaining
  end

  test "expired credits don't absorb charges" do
    @account.credit_grants.delete_all
    expired = @account.grant_credits 100, source: :trial, expires_at: 1.day.ago
    live = @account.grant_credits 100, source: :top_up, expires_at: 1.year.from_now
    stub_replies "x", cost: 0.5

    respond(@user.chats.start("Hello", model: ChatModel.default_for(@user)))

    assert_equal [ 100, 50 ], [ expired.reload.remaining, live.reload.remaining ]
  end

  test "expired credits don't count" do
    @account.credit_grants.delete_all
    @account.grant_credits 100, source: :trial, expires_at: 1.day.ago

    assert_equal 0, @account.credit_balance
  end

  test "without credits nothing is sent to the model" do
    @account.credit_grants.delete_all
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.reload.failed?
    assert_match "out of credits", chat.reply_error
    assert_equal 0, model_calls(chat)
  end

  test "owners hear once a day when credits run out" do
    @account.credit_grants.delete_all

    assert_enqueued_email_with AccountMailer, :credits_exhausted, args: [ @account ] do
      2.times { respond(@user.chats.start("Hello", model: ChatModel.default_for(@user))) }
    end
    assert_enqueued_emails 1
  end

  test "running out mid-answer stops before the next request and bills no more" do
    @account.credit_grants.delete_all
    @account.grant_credits 50, source: :top_up, expires_at: 1.year.from_now
    connect_fake_tools(@user)
    stub_replies tool_call(:fake_tools_list_tickets, status: "open"), "OK.", cost: 1
    chat = @user.chats.start("Summarize the requests", model: ChatModel.default_for(@user))

    respond(chat)

    assert_equal 1, model_calls(chat)
    assert chat.reload.failed?
    assert_equal 0, @account.credit_balance
  end

  test "free models cost nothing, up to a daily number of model requests" do
    @account.credit_grants.delete_all
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", free: true } ]
    stub_replies "A free answer", cost: 1

    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    respond(chat)

    assert chat.reload.idle?
    assert_equal 0, @account.credit_charges.sole.amount
    assert_one_free_request_used
  end

  test "deleting a chat neither skips its uncharged calls nor gives back free requests" do
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", free: true } ]
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }
    usages = RubyLLM::ActiveRecord::Usage.where(owner: @account)

    assert_no_difference -> { usages.count } do
      chat.destroy!
    end
    assert_one_free_request_used
  end

  test "a free model past its daily limit says so, without telling owners credits ran out" do
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", free: true } ]
    use_free_requests Plan::FREE_REQUESTS_PER_DAY

    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    assert_no_enqueued_emails { respond(chat) }

    assert_match "free model", chat.reload.reply_error
  end

  test "scheduled agents skip their run when credits are gone" do
    @account.credit_grants.delete_all

    assert_enqueued_email_with AccountMailer, :credits_exhausted, args: [ @account ] do
      assert_no_difference -> { Chat.count } do
        Agent.run_due
      end
    end
    assert agents(:daily_summary).reload.next_run_at.future?
  end

  test "without billing, a new account gets no trial and leaves the owner's trial unclaimed" do
    sam = Identity.create!(email_address: "sam@new.example")

    account = without_billing { Account.create_with_owner(name: "Initech", owner_identity: sam, owner_name: "Sam") }

    assert_empty account.credit_grants
    assert sam.reload.trial_available?
  end

  test "without billing, chats answer without credits and nothing is charged" do
    @account.credit_grants.delete_all
    stub_replies "An answer", cost: 1
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    without_billing do
      assert_no_enqueued_emails { respond(chat) }
    end

    assert chat.reload.idle?
    assert_equal 1, model_calls(chat)
    assert_empty @account.credit_charges
  end

  test "without billing, free models have no daily limit" do
    Rails.configuration.x.chat_models = [ { id: "fake-model", provider: "fake", name: "Sample Model", free: true } ]
    use_free_requests Plan::FREE_REQUESTS_PER_DAY
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    without_billing { respond(chat) }

    assert chat.reload.idle?
  end

  test "without billing, scheduled agents run without credits" do
    @account.credit_grants.delete_all

    without_billing do
      assert_no_enqueued_emails do
        assert_difference -> { Chat.count }, 1 do
          Agent.run_due
        end
      end
    end
  end

  private
    def use_free_requests(count)
      count.times { RubyLLM::ActiveRecord::Usage.create!(owner: @account, model: "fake-model", provider: "fake", operation: "chat", status: "succeeded") }
    end

    def assert_one_free_request_used
      free_model = ChatModel.default_for(@user)
      use_free_requests Plan::FREE_REQUESTS_PER_DAY - 2
      assert @account.can_spend?(free_model), "More than one free request was used"
      use_free_requests 1
      assert_not @account.can_spend?(free_model), "No free request was used"
    end
end
