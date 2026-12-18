require "test_helper"

class Project::PeopleTest < ActiveSupport::TestCase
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
end
