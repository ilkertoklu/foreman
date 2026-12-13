require "test_helper"

class Connections::ReadToolsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "someone else's connection can't be listed" do
    connect_fake_tools_to_watch
    other = connect_fake_tools(users(:mike_acme))
    get connection_read_tools_path(other)
    assert_response :not_found
  end

  private
    def connect_fake_tools_to_watch
      @connection = connect_fake_tools(users(:amy_acme))
    end
end
