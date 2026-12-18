require "test_helper"

class Project::HqTest < ActiveSupport::TestCase
  setup do
    @acme = accounts(:acme)
    @hq = projects(:acme_hq)
    @amy, @mike, @guest = users(:amy_acme), users(:mike_acme), users(:customer_acme)
  end

  test "a new account opens with its HQ, named after it, its owner in it" do
    account = Account.create_with_owner(name: "Initech", owner_identity: Identity.create!(email_address: "sam@new.example"), owner_name: "Sam")
    owner = account.users.sole

    assert account.hq.hq?
    assert_equal "Initech", account.hq.name
    assert_equal owner, account.hq.creator
    assert_includes owner.visible_projects, account.hq
  end

  test "the HQ is guided by its account's instructions and templates, any other project by its own" do
    assert_equal @acme, @hq.guidance_owner
    assert_equal projects(:budget), projects(:budget).guidance_owner
  end

  test "owners and members are in it from the day they join, guests never are" do
    newcomer = @acme.users.create!(identity: Identity.create!(email_address: "newcomer@acme.example"), name: "New Member")

    assert_equal [ @amy, @mike, users(:bob_acme), newcomer ].sort_by(&:id), @hq.viewers.sort_by(&:id)
    assert_includes newcomer.visible_projects, @hq
    assert_not_includes @guest.visible_projects, @hq
  end

  test "a guest can't be let in or chosen" do
    @hq.let_in(@guest)
    @hq.seat([ @guest ])

    assert_empty @hq.reload.guests
    assert_empty @hq.people_to_choose_from
  end

  test "it stays open to everyone and can't be deleted" do
    assert_not @hq.update(all_access: false)
    assert_equal [ "The account’s project stays open to everyone in the account." ], @hq.errors.full_messages
    assert_not @hq.destroy
    assert Project.exists?(@hq.id)
  end

  test "it is renamed with its account and only with it" do
    assert_not @hq.update(name: "Head office")
    assert_equal [ "The account’s project has the account’s name. To change it, rename the account." ], @hq.errors.full_messages

    @acme.update!(name: "Acme Pumps")

    assert_equal "Acme Pumps", @hq.reload.name
  end

  test "its instructions are the account's" do
    assert_not @hq.update(instructions: "Keep it short.")
    assert_equal [ "The account’s project has no instructions of its own. Its chats read the account’s instructions." ], @hq.errors.full_messages
  end

  test "it goes when its account goes" do
    @acme.incinerate

    assert_not Project.exists?(@hq.id)
  end

  test "it comes first among the projects" do
    assert_equal @hq, Project.visible_to(@mike).hq_first.alphabetically.first
    assert_equal @hq, JumpPanel.new(@mike).projects.first
  end
end
