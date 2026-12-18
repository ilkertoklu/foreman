require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "connects with a session" do
    session = identities(:amy).sessions.create!
    cookies.signed[:session_token] = session.signed_id

    connect
    assert_equal identities(:amy), connection.current_identity
  end

  test "rejects a device that was signed out" do
    session = identities(:amy).sessions.create!
    cookies.signed[:session_token] = session.signed_id
    session.destroy

    assert_reject_connection { connect }
  end

  test "rejects connections without one" do
    assert_reject_connection { connect }
  end
end
