require "test_helper"

class PublicAddressTest < ActiveSupport::TestCase
  test "an address written out is its own address, without asking DNS" do
    resolving_every_name_to("10.0.0.5") do
      assert_equal "93.184.216.34", PublicAddress.for("93.184.216.34")
      assert_equal "2606:2800:220:1:248:1893:25c8:1946", PublicAddress.for("2606:2800:220:1:248:1893:25c8:1946")
      assert PublicAddress.private?("::1")
    end
  end

  test "a name is pinned to its public address and refused when it points inside" do
    assert_equal NameResolutionTestHelper::PUBLIC_ADDRESS_OF_SAMPLE_SITES, PublicAddress.for("mcp.sample.example")
    resolving_every_name_to("169.254.169.254") { assert PublicAddress.private?("mcp.sample.example") }
  end
end
