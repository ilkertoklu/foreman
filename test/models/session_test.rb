require "test_helper"

class SessionTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  test "is marked used at most once a day" do
    freeze_time
    session = identities(:amy).sessions.create!(updated_at: 2.days.ago)

    session.resume
    assert_equal Time.current, session.updated_at

    assert_no_changes -> { session.reload.updated_at } do
      travel(1.hour) { session.resume }
    end
  end

  test "sessions idle for three months stop working and are deleted" do
    idle = identities(:amy).sessions.create!(updated_at: 4.months.ago)
    used = identities(:amy).sessions.create!

    assert_nil Session.active.find_signed(idle.signed_id)
    Session.cleanup

    assert_not Session.exists?(idle.id)
    assert Session.exists?(used.id)
  end

  test "signing a device out reconnects the person's open streams, so that device's are refused while the others connect again" do
    session = identities(:amy).sessions.create!

    assert_broadcasts "action_cable/#{identities(:amy).to_gid_param}", 1 do
      session.destroy
    end
    assert_nil Session.active.find_signed(session.signed_id)
  end
end
