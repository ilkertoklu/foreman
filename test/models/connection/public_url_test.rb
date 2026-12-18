require "test_helper"

class Connection::PublicUrlTest < ActiveSupport::TestCase
  setup { @user = users(:amy_acme) }

  test "custom servers must be public https addresses" do
    {
      "http://93.184.216.34/mcp" => "must start with https://",
      "https://127.0.0.1/mcp" => "must point to a public server",
      "https://169.254.169.254/latest" => "must point to a public server",
      "https://10.0.0.5/mcp" => "must point to a public server",
      "https://[::1]/mcp" => "must point to a public server"
    }.each do |url, error|
      connection = @user.connections.new(integration_key: "custom", name: "X", url: url)
      assert_not connection.valid?, url
      assert_includes connection.errors[:url], error, url
    end

    assert @user.connections.new(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t").valid?
    assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://[64:ff9b::a00:5]/mcp", access_token: "t").valid?
    assert @user.connections.new(integration_key: "custom", name: "X", url: "https://[2606:2800:220:1:248:1893:25c8:1946]/mcp", access_token: "t").valid?
  end

  test "a name that resolves to a private address is refused" do
    assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://localhost/mcp", access_token: "t").valid?

    resolving_every_name_to("fd00::5") do
      assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://internal.example/mcp", access_token: "t").valid?
    end
  end

  test "a custom server changed to plain http is refused at use time" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)
    connection.update_column(:url, "http://93.184.216.34/mcp")

    assert_raises(ConnectionServer::Unreachable) { Connection.find(connection.id).mcp.tools }
  end

  test "a custom server whose address turned private is refused at use time" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)
    connection.update_column(:url, "https://10.0.0.5/mcp")

    assert_raises(ConnectionServer::Unreachable) { Connection.find(connection.id).mcp.tools }
  end

  test "a custom server is reached at the address its name was checked at, so the name can't turn private in between" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://mcp.sample.example/mcp", access_token: "t", status: :connected)
    reached_at = []
    @stubs.post("/mcp") { reached_at << @stubs.ipaddr; [ 401, {}, "" ] }

    assert_raises(ConnectionServer::Refused) { Connection.find(connection.id).mcp.tools }
    assert_equal [ NameResolutionTestHelper::PUBLIC_ADDRESS_OF_SAMPLE_SITES ], reached_at
  end
end
