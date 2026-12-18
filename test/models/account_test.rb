require "test_helper"

class AccountTest < ActiveSupport::TestCase
  setup do
    @acme = accounts(:acme)
    @amy, @mike, @guest = users(:amy_acme), users(:mike_acme), users(:customer_acme)
  end

  test "is created with its owner and a seven digit external id" do
    account = Account.create_with_owner(name: "Initech", owner_identity: Identity.create!(email_address: "sam@new.example"), owner_name: "Sam")

    assert_match(/\A\d{7}\z/, account.external_id.to_s)
    assert_equal "/#{account.external_id}", account.slug
    assert account.users.sole.owner?
    assert account.join_code.present?
  end

  test "its members are the people still in it, guests aside, and a member's teammates are the others" do
    users(:mike_acme).update!(deactivated_at: Time.current)

    assert_equal users(:amy_acme, :bob_acme), accounts(:acme).members.to_a
    assert_equal [ users(:bob_acme) ], users(:amy_acme).teammates.to_a

    users(:mike_acme).update!(deactivated_at: nil)
    assert_equal users(:mike_acme, :bob_acme), users(:amy_acme).teammates.to_a
  end

  test "connecting Teams adds the organization once, keeps who added it on a reconnect, and leaves one another account holds" do
    organization = MicrosoftSignIn::Organization.new(tenant_id: "tenant-acme", name: "Acme Inc.")

    assert @acme.connect_teams(organization, by: @amy)
    assert_equal [ "tenant-acme", "Acme Inc.", @amy ], @acme.teams_place.then { [ it.tenant_id, it.name, it.added_by ] }

    assert_no_difference -> { TeamsPlace.count } do
      assert @acme.reload.connect_teams(organization.with(name: "Acme Holding"), by: @mike)
    end
    assert_equal [ "Acme Holding", @amy ], [ @acme.teams_place.name, @acme.teams_place.added_by ]

    globex = accounts(:globex)
    assert_not globex.connect_teams(organization, by: users(:zoe_globex))
    assert_not globex.reload.teams_place
  end

  test "is not created without a name, and neither is its owner" do
    assert_no_difference -> { User.count } do
      assert_raises(ActiveRecord::RecordInvalid) do
        Account.create_with_owner(name: "", owner_identity: identities(:zoe), owner_name: "Zoe")
      end
    end
  end

  test "a name is at most 100 characters, and one saved before the cap doesn't stop other changes" do
    account = accounts(:acme)

    assert_not account.update(name: "a" * (Account::MAX_NAME + 1))
    assert account.errors.of_kind?(:name, :too_long)
    assert account.update(name: "a" * Account::MAX_NAME)

    account.update_column :name, "a" * (Account::MAX_NAME + 1)
    assert account.reload.update(web_search_enabled: true)
  end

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

  test "removing a member stops their answers in progress" do
    mike = users(:mike_acme)
    chat = mike.chats.start("Hello", model: ChatModel.default_for(mike))

    mike.deactivate

    assert chat.reload.cancelled?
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

  test "everyone in the account sees the new name, its initials and the renamed HQ in their bar and jump panel" do
    [ @amy, @mike ].each do |person|
      streams = broadcasts_to(person) { @acme.update!(name: "Atlas Grocers") }

      assert_equal "Atlas Grocers", updated(streams, "[data-account-name]")
      assert_equal "Atlas Grocers", updated(streams, "[data-project-name='#{@acme.hq.id}']")

      row = replaced(streams, dom_id(@acme, :menu))
      assert_equal "Atlas Grocers", row["title"]
      assert_equal "true", row["aria-current"]
      assert_equal "AG", row.at_css(".bar__account-mark").text
      assert streams.all? { it["data-sent-at"].to_i.positive? }

      @acme.update!(name: "Acme")
    end
  end

  test "a guest sees the new name without the HQ they aren't in" do
    streams = broadcasts_to(@guest) { @acme.update!(name: "Atlas Grocers") }

    assert_equal "Atlas Grocers", updated(streams, "[data-account-name]")
    assert_equal "Atlas Grocers", replaced(streams, dom_id(@acme, :menu))["title"]
    assert_nil updated(streams, "[data-project-name='#{@acme.hq.id}']")
  end

  test "someone in the account who is looking at another of their accounts sees the new name in their list of accounts" do
    beta = Account.create_with_owner(name: "Beta", owner_identity: identities(:amy), owner_name: "Amy Young")
    elsewhere = beta.users.sole

    streams = broadcasts_to(elsewhere) { @acme.update!(name: "Atlas Grocers") }

    row = replaced(streams, dom_id(@acme, :menu))
    assert_equal "Atlas Grocers", row["title"]
    assert_nil row["aria-current"]
    assert_equal project_path(@acme.hq, script_name: @acme.slug), row["href"]
    assert_nil streams.find { it["targets"] == "[data-account-name]" }
  end

  test "other accounts' people hear nothing, and nothing is sent unless the name changed" do
    assert_empty broadcasts_to(users(:zoe_globex)) { @acme.update!(name: "Atlas Grocers") }
    assert_empty broadcasts_to(@amy) { @acme.update!(web_search_enabled: !@acme.web_search_enabled) }
  end

  private
    def broadcasts_to(person, &)
      capture_turbo_stream_broadcasts([ person, :navigation_names ], &)
    end

    def updated(streams, target)
      streams.find { it["action"] == "update" && (it["target"] == target || it["targets"] == target) }&.at_css("template")&.inner_html
    end

    def replaced(streams, target)
      Nokogiri::HTML5.fragment(streams.find { it["action"] == "replace" && it["target"] == target }.at_css("template").inner_html).element_children.first
    end

    def dom_id(...)
      ActionView::RecordIdentifier.dom_id(...)
    end

    def project_path(...)
      Rails.application.routes.url_helpers.project_path(...)
    end
end
