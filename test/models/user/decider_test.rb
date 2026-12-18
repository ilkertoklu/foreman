require "test_helper"

class User::DeciderTest < ActiveSupport::TestCase
  setup do
    @user = users(:dana_globex)
  end

  test "a person's pending decisions come from their chats and their agents' runs, oldest first, and are nobody else's" do
    assert_equal chats(:ticket_request, :support_tickets_run, :weekly_report_run), @user.pending_decisions.map { it.message.chat }
    assert_empty users(:zoe_globex).pending_decisions
  end

  test "a decided call is no longer pending" do
    decided = ruby_llm_tool_calls(:ticket_request)

    chats(:ticket_request).decide decided, approved: false

    assert_equal ruby_llm_tool_calls(:support_tickets_run, :weekly_report_run), @user.pending_decisions.to_a
  end

  test "a person decides in exactly the chats that name them as deciders" do
    amy, mike = users(:amy_acme), users(:mike_acme)
    shared, with_approver = agents(:daily_summary), agents(:github_triage)
    [ shared, with_approver ].each { it.update!(project: projects(:budget)) }
    with_approver.update_approvers [ mike ]
    chats = [
      amy.chats.start("Hello", model: ChatModel.default_for(amy)), shared.run_later, with_approver.run_later,
      shared.start_conversation("What’s open today?", by: mike), shared.start_conversation("Hi", by: amy)
    ]
    people = [ amy, mike, users(:customer_acme), users(:zoe_globex) ]

    assert_decides_as_named chats, people
    assert_equal [ mike ], chats.third.deciders.to_a
    assert_equal [ amy ], chats.fourth.deciders.to_a

    projects(:budget).update!(creator: amy, all_access: false)
    chats = Chat.find(chats.map(&:id))

    assert_decides_as_named chats, people
    assert_equal [ amy ], chats.third.deciders.to_a, "an approver who lost the project leaves it to the creator"
    assert_equal [ mike ], chats.fourth.deciders.to_a, "someone who lost the agent's project decides in their own chat"
  end

  private
    def assert_decides_as_named(chats, people)
      chats.product(people).each do |chat, person|
        assert_equal chat.deciders.include?(person), person.decidable_chats.include?(chat), "#{chat.title} / #{person.name}"
      end
    end
end
