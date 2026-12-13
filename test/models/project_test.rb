require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  setup do
    @budget = projects(:budget)
    @amy, @mike, @guest = users(:amy_acme), users(:mike_acme), users(:customer_acme)
  end

  test "everyone who sees the project gets its new name everywhere their jump panel shows it" do
    [ @amy, @mike ].each do |person|
      streams = broadcasts_to(person) { @budget.update!(name: "2027 budget") }

      assert_equal "2027 budget", updated(streams, "[data-project-name='#{@budget.id}']")
      assert streams.all? { it["data-sent-at"].to_i.positive? }

      @budget.update!(name: "2026 budget")
    end
  end

  test "whoever can't see the project hears nothing, guests have no projects in their jump panel, and nothing is sent unless the name changed" do
    @budget.update!(creator: @amy, all_access: false)

    assert_empty broadcasts_to(@mike) { @budget.update!(name: "2027 budget") }
    assert_empty broadcasts_to(@guest) { @budget.update!(name: "2028 budget") }
    assert_empty broadcasts_to(users(:zoe_globex)) { @budget.update!(name: "2029 budget") }
    assert_empty broadcasts_to(@amy) { @budget.update!(description: "New description") }
  end

  test "telling everyone of a new name costs no more queries for people who can't see the project" do
    @budget.update!(creator: @amy, all_access: false)
    queries = -> { queries_during { @budget.update!(name: "#{@budget.name}+") } }
    before = queries.call

    3.times { accounts(:acme).users.create!(identity: Identity.create!(email_address: "member#{it}@acme.example"), name: "Member #{it}") }

    assert_equal before, queries.call
  end

  private
    def queries_during(&)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
      count
    end

    def broadcasts_to(person, &)
      capture_turbo_stream_broadcasts([ person, :navigation_names ], &)
    end

    def updated(streams, target)
      streams.find { it["action"] == "update" && it["targets"] == target }&.at_css("template")&.inner_html
    end

    def replaced(streams, target)
      Nokogiri::HTML5.fragment(streams.find { it["action"] == "replace" && it["target"] == target }.at_css("template").inner_html).element_children.first
    end

    def dom_id(...)
      ActionView::RecordIdentifier.dom_id(...)
    end
end
