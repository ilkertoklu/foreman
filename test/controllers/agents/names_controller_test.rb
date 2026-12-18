require "test_helper"

class Agents::NamesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:invoices)
  end

  test "the jump panel's menu fetches the rename form into its dialog, drawn with the name the agent has now" do
    cookies[:sidebar_view] = "agents"
    get chats_path
    assert_select "#jump_panel a[href=?][data-turbo-frame=dialog_form]", edit_agent_name_path(@agent), text: /Rename/

    get edit_agent_name_path(@agent), headers: { "Turbo-Frame" => "dialog_form" }
    assert_select "turbo-frame#dialog_form form[action=?]", agent_name_path(@agent) do
      assert_select "#dialog_form_title", "Rename the agent"
      assert_select "input[name='agent[name]'][value=?][autofocus]", @agent.name
    end
  end

  test "renaming shows the new name everywhere it shows, the agent page's heading too" do
    get agent_path(@agent)
    assert_select "h1 [data-agent-name=?]", @agent.id.to_s, @agent.name

    patch agent_name_path(@agent), params: { agent: { name: "Invoice <summary>" } }, as: :turbo_stream

    assert_equal "Invoice <summary>", @agent.reload.name
    assert_turbo_stream action: :update, targets: "[data-agent-name='#{@agent.id}']" do
      assert_select "template", "Invoice <summary>"
    end
  end

  test "a blank name comes back in the dialog with the reason, and the name stays" do
    patch agent_name_path(@agent), params: { agent: { name: "  " } }, headers: { "Turbo-Frame" => "dialog_form" }

    assert_response :unprocessable_content
    assert_select "turbo-frame#dialog_form input[name='agent[name]'][aria-invalid=true]"
    assert_select "turbo-frame#dialog_form .field__error"
    assert_equal "Summarize invoices", @agent.reload.name
  end

  test "only the agent's owner renames it" do
    sign_in_as identities(:mike)

    get edit_agent_name_path(@agent)
    assert_response :not_found

    patch agent_name_path(@agent), params: { agent: { name: "Someone else’s name" } }, as: :turbo_stream
    assert_response :not_found
  end
end
