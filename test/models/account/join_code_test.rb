require "test_helper"

class Account::JoinCodeTest < ActiveSupport::TestCase
  test "joining adds a member once" do
    assert_difference -> { accounts(:acme).users.count }, 1 do
      2.times { accounts(:acme).join(identities(:zoe), name: "Zoe") }
    end
    assert accounts(:acme).users.find_by(identity: identities(:zoe)).member?
  end

  test "a removed member leaves the projects they were invited to and doesn't regain them by joining again" do
    mike = users(:mike_acme)
    project = users(:amy_acme).projects.create!(name: "Private", all_access: false)
    project.accesses.create!(user: mike)

    mike.deactivate
    assert_empty project.reload.members

    accounts(:acme).join(identities(:mike), name: "Mike")
    assert_not_includes mike.reload.visible_projects, project
  end

  test "a removed member who joins again is the same member, active again" do
    mike = users(:mike_acme)
    mike.deactivate

    assert_no_difference -> { User.count } do
      accounts(:acme).join(identities(:mike), name: "Mike D.")
    end
    assert_not mike.reload.deactivated?
    assert_equal "Mike D.", mike.name
  end
end
