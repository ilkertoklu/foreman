require "test_helper"

class FirstAgentsHelperTest < ActionView::TestCase
  include AgentsHelper

  setup do
    @user = users(:mike_acme)
    stub_oauth_apps :google
  end

  test "the start button puts every tool it connects in the object case, not only the last" do
    assert_equal "Connect Google Calendar and Gmail, then start", first_agent_start_label(meeting_preparation)
  end

  test "with nothing to connect it only starts" do
    %w[ google_calendar gmail ].each { @user.connections.create!(integration_key: it, access_token: "t", status: :connected) }

    assert_equal "Start", first_agent_start_label(meeting_preparation)
  end

  private
    def meeting_preparation
      FirstAgent.new(@user, role: "sales", recipe: "customer_meeting_prep")
    end
end
