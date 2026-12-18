require "test_helper"

class TeamsConversationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, TeamsBotTestHelper

  setup { @amy = users(:amy_acme) }

  test "someone Foreman doesn't know from a Microsoft sign-in is sent to sign in" do
    assert_no_difference -> { Chat.count } do
      receive teams_activity("Hello", from: "oid-stranger")
    end

    assert_match "[Sign in to Foreman with Microsoft](http://example.com/session/new)", teams_texts.sole
  end

  test "a question starts a chat in the person's account and the answer comes back to Teams" do
    stub_replies "There are three open tickets."

    perform_enqueued_jobs { receive teams_activity("What are the open tickets?") }

    chat = @amy.chats.sole
    assert_nil chat.trigger, "listed among the person's chats"
    assert_equal "What are the open tickets?", chat.messages.where(role: "user").sole.content
    assert_equal "There are three open tickets.\n\n[Open in Foreman](http://example.com/1000001/chats/#{chat.id})", teams_texts.last
    assert_equal "activity-1", @teams_messages.last["replyToId"]
    assert_includes @teams_messages.map { it["type"] }, "typing"
    assert_not TeamsConversation.sole.awaiting_reply?
  end

  test "the next message goes on the same chat, and a long pause or “new” starts another" do
    perform_enqueued_jobs do
      receive teams_activity("First question")
      receive teams_activity("Second question", id: "activity-2")
    end
    assert_equal 1, @amy.chats.count
    assert_equal 4, @amy.chats.sole.messages.count

    travel TeamsConversation::FRESH_AFTER + 1.minute do
      perform_enqueued_jobs { receive teams_activity("Third question", id: "activity-3") }
    end
    assert_equal 2, @amy.chats.count

    perform_enqueued_jobs do
      receive teams_activity("new", id: "activity-4")
      receive teams_activity("Fourth question", id: "activity-5")
    end
    assert_equal 3, @amy.chats.count
    assert_includes teams_texts, "I’ve started a new chat. Write your question."
  end

  test "a message that arrives with another one opening the same conversation is still heard" do
    opening_the_same_conversation = -> { identities(:amy).teams_conversations.create!(conversation_id: "personal-amy", user: @amy, service_url: TeamsBotTestHelper::SERVICE_URL) }

    perform_enqueued_jobs do
      racing(opening_the_same_conversation) { receive teams_activity("What are the open tickets?") }
    end

    assert_equal "What are the open tickets?", TeamsConversation.sole.chat.messages.where(role: "user").sole.content
  end

  test "a message that starts with an agent's name still goes to the person's own assistant" do
    agents(:daily_summary).update!(project: projects(:budget))
    identities(:mike).update!(microsoft_tenant_id: "tenant-acme", microsoft_user_id: "oid-mike")

    perform_enqueued_jobs { receive teams_activity("Daily support summary: what’s on today?", from: "oid-mike", conversation: "personal-mike") }

    chat = users(:mike_acme).chats.sole
    assert_nil chat.agent
    assert_equal "Daily support summary: what’s on today?", chat.messages.where(role: "user").sole.content
  end

  test "a question waiting on the person is asked in Teams with a link to answer it" do
    stub_replies tool_call(:ask_person, question: "Which invoice?", options: [ { label: "October", then: "" }, { label: "November", then: "" } ], recommended: 1, reason: "The latest invoice."),
      "OK."

    perform_enqueued_jobs { receive teams_activity("Send the invoice") }

    chat = @amy.chats.sole
    assert_equal "I have a question before I go on:\n\nWhich invoice?\n1. October\n2. November (recommended)\n\n" \
      "[Answer in Foreman](http://example.com/1000001/chats/#{chat.id}##{ActionView::RecordIdentifier.dom_id(chat.undecided_tool_calls.sole)})", teams_texts.last
  end

  test "an answer waiting for a service to be connected says which and links the chat" do
    stub_replies tool_call(:connect_service, service: "atlassian"), "OK."

    perform_enqueued_jobs { receive teams_activity("Summarize my notes in Confluence") }

    chat = @amy.chats.sole
    assert_equal "I need a Jira and Confluence connection to go on: [Connect it in Foreman](http://example.com/1000001/chats/#{chat.id})", teams_texts.last
  end

  test "a change waiting for approval is linked from Teams, and the answer follows the approval" do
    connect_fake_tools(@amy)
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "OK."

    perform_enqueued_jobs { receive teams_activity("Open a ticket for the invoice") }

    chat = @amy.chats.sole
    assert chat.reload.waiting_for_approval?
    assert_equal "I need your approval to go on: [Approve in Foreman](http://example.com/1000001/chats/#{chat.id})", teams_texts.last

    perform_enqueued_jobs { receive teams_activity("What happened?", id: "activity-2") }
    assert_equal "I need your approval to go on: [Approve in Foreman](http://example.com/1000001/chats/#{chat.id})", teams_texts.last
    assert_equal "What happened?", chat.queued_messages.sole.content

    stub_replies "Ticket opened."
    perform_enqueued_jobs { chat.decide chat.undecided_tool_calls.sole, approved: true }
    assert_match(/\ATicket opened\./, teams_texts.last)
    assert_equal [ "Open a ticket for the invoice", "What happened?" ], chat.messages.questions.order(:id).pluck(:content)
  end

  test "a message written while the answer runs joins it, and one reply carries both answers" do
    stub_replies "There are three open tickets.", "The oldest is from Atlas Grocers."
    while_answering { receive teams_activity("Which is the oldest?", id: "activity-2") }

    receive teams_activity("What are the open tickets?")
    chat = @amy.chats.sole
    respond(chat)
    perform_enqueued_jobs only: TeamsBot::ReplyJob

    assert_equal [ "What are the open tickets?", "Which is the oldest?" ], chat.messages.questions.order(:id).pluck(:content)
    replies = teams_texts.grep(/Open in Foreman/)
    assert_equal [ "There are three open tickets.\n\nThe oldest is from Atlas Grocers.\n\n[Open in Foreman](http://example.com/1000001/chats/#{chat.id})" ], replies
    assert_not TeamsConversation.sole.awaiting_reply?
  end

  test "an answer that fails says why" do
    stub_replies RubyLLM::RateLimitError.new(nil)

    perform_enqueued_jobs { receive teams_activity("A question") }

    assert_match "[Open the chat in Foreman]", teams_texts.last
  end

  test "an answer to a question asked on the web stays on the web" do
    perform_enqueued_jobs { receive teams_activity("A question") }
    replies = teams_texts.size

    perform_enqueued_jobs { @amy.chats.sole.post "A question from the web" }

    assert_equal replies, teams_texts.size
  end

  test "adding the bot to a personal chat greets the person" do
    receive teams_activity(nil, type: "conversationUpdate", membersAdded: [ { id: "28:foreman" } ])

    assert_equal TeamsConversation::GREETING, teams_texts.sole
  end

  private
    def receive(activity)
      TeamsBot.receive TeamsBot::Activity.new(activity)
    end
end
