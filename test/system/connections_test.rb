require "application_system_test_case"

class ConnectionsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "typing narrows the catalog to the services that match and hides the categories left empty" do
    visit connections_path

    fill_in "Search tools", with: "hubs"
    assert_selector ".service__name", text: "HubSpot"
    assert_no_selector ".service__name", text: "GitHub"
    assert_no_selector ".services__label", text: "Files"

    fill_in "Search tools", with: "calendar"
    assert_selector ".service__name", text: "Google Calendar"
    assert_selector ".service__name", text: "Outlook"

    fill_in "Search tools", with: "HUBSPOT"
    assert_selector ".service__name", text: "HubSpot"

    fill_in "Search tools", with: "Salesforce"
    assert_text "No tool has that name"
    assert_selector "[role=status]", text: "No tool has that name", visible: :all
    assert_no_selector ".service"

    find_field("Search tools").send_keys(:escape)
    assert_selector ".service__name", text: "GitHub"
    assert_no_text "No tool has that name"
  end

  test "a service's Connect button says what comes next in a dialog before leaving the page" do
    visit connections_path

    within("#integration_jira_and_confluence") { click_on "Connect" }

    within("dialog[open]") do
      assert_selector "h2", text: "Connect Jira and Confluence"
      assert_text "Next · Atlassian sign-in page"
      assert_button "Continue"
      click_on "Cancel"
    end
    assert_no_selector "dialog[open]"
    assert_current_path connections_path
  end

  test "Add server opens the server form under the servers, and Cancel folds it away" do
    visit connections_path

    within("#mcp_servers") { click_on "Add server" }
    within("#add_mcp_server") do
      assert_field "Name", focused: true
      assert_field "HTTPS address"
      assert_field "Access token"
      click_on "Cancel"
    end
    assert_no_selector "#add_mcp_server"
  end

  test "a new chat opens the services in a dialog, each Connect on top of it, from Connect a tool or More tools" do
    visit new_chat_path(welcome: true)

    click_on "More tools"
    within("dialog[open]") { click_on "Done" }
    assert_no_selector "dialog[open]"

    click_on "Connect a tool"
    within("dialog[open]") do
      assert_selector "h2", text: "Connect a tool"
      fill_in "Search tools", with: "jira"
      assert_no_text "Google Drive"
      within(".connect-picker__service", text: "Jira and Confluence") { click_on "Connect" }
    end

    within(all("dialog[open]").last) do
      assert_selector "h2", text: "Connect Jira and Confluence"
      click_on "Cancel"
    end
    within("dialog[open]") { click_on "Done" }
    assert_no_selector "dialog[open]"
  end

  test "the connected tools and Connect a tool sit in one row under the reply box, starting at its edge" do
    [ 0, 1, 2, 11 ].each do |connected|
      connect_tools connected

      [ [ 1440, 900 ], [ 390, 844 ] ].each do |width, height|
        page.current_window.resize_to(width, height)
        visit new_chat_path

        assert_eventually("At #{width}px with #{connected} tools the row doesn't sit under the reply box") { tools_row_under_the_reply_box?(tools: connected) }
        assert_no_horizontal_scroll
      end
    end
  ensure
    page.current_window.resize_to(1440, 900)
  end

  private
    def connect_tools(count)
      user = users(:amy_acme)
      user.connections.delete_all
      count.times do |index|
        user.connections.create!(integration_key: "custom", name: "Server #{index}", url: "https://93.184.216.#{index + 1}/mcp", status: :connected, access_token: "t")
      end
    end

    def tools_row_under_the_reply_box?(tools:)
      layout = page.evaluate_script <<~JS
        (() => {
          document.getAnimations()
            .filter((animation) => animation.effect.getComputedTiming().endTime !== Infinity)
            .forEach((animation) => animation.finish())
          const box = document.querySelector(".chat-start .composer").getBoundingClientRect()
          const services = document.querySelector(".chat-start__services")
          const row = services.getBoundingClientRect()
          const connect = services.querySelector(".chat-start__connect-service").getBoundingClientRect()
          return {
            boxLeft: box.left, boxRight: box.right, boxBottom: box.bottom,
            rowLeft: row.left, rowRight: row.right, rowTop: row.top,
            connectLeft: connect.left, connectRight: connect.right,
            tools: services.querySelectorAll(".chat-start__service").length
          }
        })()
      JS

      layout["tools"] == tools &&
        (layout["rowLeft"] - layout["boxLeft"]).abs <= 1 && layout["rowRight"] <= layout["boxRight"] + 1 &&
        layout["rowTop"] >= layout["boxBottom"] && layout["rowTop"] - layout["boxBottom"] <= 24 &&
        layout["connectLeft"] >= layout["boxLeft"] && layout["connectRight"] <= layout["boxRight"] + 1
    end
end
