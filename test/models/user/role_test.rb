require "test_helper"

class User::RoleTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
  end

  test "an owner manages members, guests and other owners, but not the account's only owner" do
    guest = users(:customer_acme)

    assert @mike.manageable_by?(@amy)
    assert guest.manageable_by?(@amy)
    assert_not @amy.manageable_by?(@amy), "the only owner can't step down or leave"
    assert_not guest.manageable_by?(@mike)
    assert_not users(:dana_globex).manageable_by?(@amy)

    @mike.update!(role: :owner)
    assert @amy.manageable_by?(@mike)
    assert @amy.manageable_by?(@amy)
  end

  test "an owner made a member has their open streams reconnect and check their access again, while the last owner stays and keeps theirs" do
    @mike.owner!

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert @mike.demote_unless_last_owner
    end
    assert @mike.member?

    assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
      assert_not @amy.demote_unless_last_owner
    end
  end

  test "a guest made a member has their open streams reconnect, while a rename leaves them open" do
    guest = users(:customer_acme)

    assert_broadcasts "action_cable/#{guest.identity.to_gid_param}", 1 do
      guest.become_member
    end

    assert_no_broadcasts "action_cable/#{guest.identity.to_gid_param}" do
      guest.update!(name: "Dana Scott")
    end
  end
end
