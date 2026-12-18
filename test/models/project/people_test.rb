require "test_helper"

class Project::PeopleTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  setup do
    @project = projects(:budget)
    @bob = users(:bob_acme)
  end

  test "an open project has everyone in the account and its guests" do
    assert_equal [ users(:amy_acme), @bob, users(:mike_acme), users(:customer_acme) ], @project.people
  end

  test "an invite-only project has who started it, the owners, the people put on it and its guests" do
    @project.update!(creator: users(:mike_acme), all_access: false)
    assert_equal [ users(:amy_acme), users(:mike_acme), users(:customer_acme) ], @project.people

    @project.accesses.create!(user: @bob)
    assert_equal [ users(:amy_acme), @bob, users(:mike_acme), users(:customer_acme) ], @project.reload.people
  end

  test "the account's own project has everyone but guests" do
    assert_equal [ users(:amy_acme), @bob, users(:mike_acme) ], projects(:acme_hq).people
  end

  test "the people chosen on a project are seated by the save that names them, and a save that fails seats nobody" do
    amy, mike = users(:amy_acme), users(:mike_acme)
    project = amy.projects.create!(name: "Launch", all_access: false, person_ids: [ "", mike.id.to_s ])
    assert_equal [ mike ], project.members

    assert_not project.update(name: "", person_ids: [ "" ])
    assert_equal [ mike ], project.reload.members

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      project.update!(person_ids: [ "" ])
    end
    assert_empty project.reload.members
  end

  test "a person ticked on a form that can't be saved stays ticked" do
    project = users(:amy_acme).projects.new(all_access: false, person_ids: [ users(:mike_acme).id.to_s ])

    assert project.chosen?(users(:mike_acme))
    assert_not project.chosen?(@bob)
    assert @project.chosen?(users(:amy_acme)), "with nobody chosen yet, the people seated now stay ticked"
  end
end
