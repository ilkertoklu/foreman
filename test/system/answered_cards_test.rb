require "application_system_test_case"

class AnsweredCardsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  teardown do
    page.current_window.resize_to 1440, 900
  end

  test "on a desk and on a phone, settled cards say what was answered, link the agent and name the connected service" do
    question, proposal, connect = answered_question, approved_proposal, connected_request
    agent = @amy.agents.find_by!(proposal: proposal.tool_calls.sole)

    [ [ 1440, 900 ], [ 390, 844 ] ].each do |width, height|
      page.current_window.resize_to width, height

      visit chat_path(question)
      find(".tool-activity__summary", text: "Question · Amy Young answered").click
      find(".tool-group__summary", text: "Question").click
      find(".tool-call__summary", text: "Ask a person").click
      assert_selector ".tool-call__answer", text: "Answer: Promotion price ($990)"
      assert_no_text "chose option"
      assert_no_horizontal_scroll

      visit chat_path(proposal)
      within(".agent-proposal") do
        assert_selector ".agent-proposal__adopted a", text: "Invoice reminder"
        find(".agent-proposal__adopted a").click
      end
      assert_current_path agent_path(agent)

      visit chat_path(connect)
      find(".tool-activity__summary", text: "Fake Mail · Amy Young connected").click
      find(".tool-group__summary", text: "Connect a tool").click
      find(".tool-call__summary", text: "Connect a tool").click
      assert_selector ".tool-call__answer", text: "Answer: Connected"
      assert_no_text "fake_mail_"
      assert_no_horizontal_scroll
    end
  end

  private
    def answered_question
      stub_replies tool_call(:ask_person, question: "Which price should I use?",
        options: [ { label: "List price ($1,200)", then: "I’ll send it at the list price." }, { label: "Promotion price ($990)", then: "I’ll send it at the promotion price." } ],
        recommended: 1, reason: "The promotion runs all month."), "I’m sending it at the promotion price."
      chat = start("Prepare a quote for Acme")
      perform_enqueued_jobs { Chat::Question.new(chat.undecided_tool_calls.sole).answer(choice: "2", by: @amy) }
      chat
    end

    def approved_proposal
      stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", trigger: "manual"), "It’s set up."
      chat = start("Remind me about overdue invoices every week")
      perform_enqueued_jobs { chat.decide(chat.undecided_tool_calls.sole, approved: true) }
      chat
    end

    def connected_request
      register_fake_integration :fake_mail, name: "Fake Mail", description: "Test", oauth: false, token: true, server: fake_tools
      stub_replies tool_call(:connect_service, service: "fake_mail"), "You have three emails in your inbox."
      chat = start("What’s in my inbox today?")
      connection = @amy.connections.create!(integration_key: "fake_mail", access_token: "secret")
      perform_enqueued_jobs { connection.verify }
      chat
    end

    def start(question)
      @amy.chats.start(question, model: ChatModel.default_for(@amy)).tap { respond(it) }
    end
end
