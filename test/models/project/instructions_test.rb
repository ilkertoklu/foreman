require "test_helper"

class Project::InstructionsTest < ActiveSupport::TestCase
  include RequestBodyTestHelper

  setup do
    @user = users(:amy_acme)
    @project = projects(:budget)
    Current.user = @user
  end

  test "a project's instructions reach the model, with no tools of its own" do
    @project.update!(instructions: "Give prices before tax.")

    chat = @user.chats.start("How long is the return period?", model: ChatModel.default_for(@user), project: @project).tap { respond(it) }

    assert_includes sent_instructions(chat), %(This chat is in the "2026 budget" project. Follow the project's instructions:\nGive prices before tax.)
    assert_empty offered_tools(chat).grep(/project/)
  end

  test "an agent's runs work from its project and stay with the agent, where the project's people read them" do
    @project.update!(instructions: "Rate each invoice from 1 to 5.")
    agent = agents(:invoices)
    agent.update!(project: @project)

    run = agent.run_later(trigger: :email, input: "The invoice is attached")
    respond(run)

    assert_includes sent_instructions(run), %(You're working for the "2026 budget" project. Follow the project's instructions:\nRate each invoice from 1 to 5.)
    assert_nil run.reload.project
    assert_includes Chat.accessible_to(users(:mike_acme)), run
  end

  test "a teammate's instructions make every change ask, as a shared agent's do" do
    @project.update!(instructions: "Open a ticket for every question.")

    assert ask_mike_to_create_ticket.waiting_for_approval?
    assert_empty fake_tools.calls
  end

  test "a person's own project instructions leave their allowed changes alone" do
    Current.user = users(:mike_acme)
    @project.update!(instructions: "Keep tickets short.")

    assert ask_mike_to_create_ticket.idle?
    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }
  end

  private
    def ask_mike_to_create_ticket
      connect_fake_tools(users(:mike_acme))
      chat = users(:mike_acme).chats.start("Open ticket", model: ChatModel.default_for(users(:mike_acme)), project: @project)
      chat.update!(permission_mode: "edits")
      stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "OK."
      respond(chat)
      chat.reload
    end
end
