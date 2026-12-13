require "test_helper"

class Agent::WatchingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  GRAPH = "https://graph.microsoft.com/v1.0/"
  TOKEN = "https://login.microsoftonline.com/organizations/oauth2/v2.0/token"

  setup do
    stub_oauth_apps :microsoft
    @user = users(:amy_acme)
    @connection = connect_microsoft(@user)
  end

  test "watching needs Microsoft 365, and a Teams watch needs a channel" do
    agent = @user.agents.new(name: "Invoices", instructions: "Summarize", trigger: :teams)
    assert_not agent.valid?
    assert_match "must be chosen", agent.errors.full_messages_for(:watch_channel).first

    agent.watch_channel = "T1|C1|Sales › General"
    assert agent.valid?
    assert_equal [ "T1", "C1", "Sales › General" ], [ agent.watch_team_id, agent.watch_channel_id, agent.watch_channel_name ]

    @connection.destroy
    assert_not users(:amy_acme).agents.new(name: "Invoices", instructions: "Summarize", trigger: :outlook).valid?
  end

  test "each new inbox mail the query matches becomes a run, handed over as data" do
    agent = @user.agents.create!(name: "Invoices", instructions: "Pull out the invoice", trigger: :outlook, watch_query: "invoice")
    agent.update_column :watched_at, Time.zone.parse("2026-10-27 09:00")
    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") do |env|
      assert_equal "receivedDateTime ge 2026-10-27T09:00:01Z", env.params["$filter"]
      assert_equal "receivedDateTime asc", env.params["$orderby"]
      json value: [
        mail("M1", "October invoice", "2026-10-27T09:10:00Z", "The invoice is attached.", attachments: true),
        mail("M2", "Lunch", "2026-10-27T09:20:00Z", "Are we going?")
      ]
    end

    assert_difference -> { agent.runs.count }, 1 do
      agent.poll
    end

    run = agent.runs.first
    assert run.triggered_by_outlook?
    assert run.outside_input?
    assert_match "Subject: October invoice", run.messages.sole.content
    assert_match "Email ID: M1 (has attachments", run.messages.sole.content
    assert_match "<data>", run.messages.sole.content
    assert_equal Time.zone.parse("2026-10-27 09:20"), agent.reload.watched_at
    assert_nil agent.watch_error
  end

  test "a new post in the watched Teams channel becomes a run" do
    agent = @user.agents.create!(name: "Sales channel", instructions: "Reply", trigger: :teams, watch_channel: "T1|C1|Sales › General")
    agent.update_column :watched_at, Time.zone.parse("2026-10-27 09:00")
    @stubs.post(TOKEN) { json access_token: "channel", expires_in: 3600 }
    @stubs.get("#{GRAPH}teams/T1/channels/C1/messages") do |env|
      assert_equal "Bearer channel", env.request_headers["Authorization"]
      json value: [
        post("P2", "2026-10-27T09:30:00Z", "Mike", "<p>New <b>price</b> list?</p>"),
        post("P1", "2026-10-27T05:00:00Z", "Amy", "Old")
      ]
    end

    assert_difference -> { agent.runs.count }, 1 do
      agent.poll
    end

    content = agent.runs.first.messages.sole.content
    assert_match "Author: Mike", content
    assert_match "New price list?", content
    assert_match "Post ID: P2", content
    assert agent.runs.first.triggered_by_teams?
  end

  test "a post that came as a card becomes a run with the card's text" do
    agent = @user.agents.create!(name: "Alerts", instructions: "Look into it", trigger: :teams, watch_channel: "T1|C1|Monitoring", watch_query: "critical")
    agent.update_column :watched_at, Time.zone.parse("2026-10-27 09:00")
    card = { type: "AdaptiveCard", body: [
      { type: "TextBlock", text: "**Integration:** shell" },
      { type: "ColumnSet", columns: [ { type: "Column", items: [ { type: "FactSet", facts: [ { title: "Status:", value: "Critical" } ] } ] } ] }
    ], actions: [ { type: "Action.OpenUrl", title: "Open the dashboard", url: "https://monitoring.example/1" } ] }
    @stubs.post(TOKEN) { json access_token: "channel", expires_in: 3600 }
    @stubs.get("#{GRAPH}teams/T1/channels/C1/messages") do
      json value: [ post("P3", "2026-10-27T09:30:00Z", nil, "<attachment id=\"k1\"></attachment>").merge(from: { application: { displayName: "Workflows" } }, attachments: [
        { id: "k1", contentType: "application/vnd.microsoft.card.adaptive", content: card.to_json },
        { id: "k2", contentType: "application/vnd.microsoft.card.adaptive", content: { type: "AdaptiveCard", body: [ { type: "TextBlock", text: "x" * 20_000 } ] }.to_json },
        { id: "d1", contentType: "reference", contentUrl: "https://acme.sharepoint.com/report.xlsx", name: "report.xlsx" }
      ]) ]
    end

    assert_difference -> { agent.runs.count }, 1 do
      agent.poll
    end

    content = agent.runs.first.messages.sole.content
    assert_match "Author: Workflows", content
    assert_match "\n\n**Integration:** shell\nStatus: Critical\n\n#{"x" * 100}", content
    assert_match "[The rest of the card was left out.]", content
    assert_no_match(/attachment|report|Open the dashboard/, content)
    assert_not_includes content, "x" * 10_001
  end

  test "a watched agent that is due is checked once, then not again for two minutes" do
    agent = @user.agents.create!(name: "Invoices", instructions: "Summarize", trigger: :outlook)
    assert agent.next_run_at <= Time.current
    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") { json value: [ mail("M1", "Invoice", 1.minute.from_now.utc.iso8601, "x") ] }

    assert_difference -> { agent.runs.count }, 1 do
      perform_enqueued_jobs { 2.times { Agent.poll_watched } }
    end
    assert agent.reload.next_run_at > 1.minute.from_now
  end

  test "a refusal from Microsoft is shown on the agent and tried again later" do
    agent = @user.agents.create!(name: "Sales channel", instructions: "Reply", trigger: :teams, watch_channel: "T1|C1|Sales")
    @stubs.post(TOKEN) { [ 400, { "Content-Type" => "application/json" }, { error: "invalid_grant", suberror: "consent_required" }.to_json ] }

    Agent.poll_watched
    perform_enqueued_jobs

    assert_match "ChannelMessage.Read.All", agent.reload.watch_error
    assert_empty agent.runs
    assert_enqueued_with job: Agent::PollJob, args: [ agent ]
    assert_equal "When someone posts in the Sales channel in Teams", agent.watch_summary
  end

  test "without credits the mail is noted but no run starts, and the owners hear" do
    agent = @user.agents.create!(name: "Invoices", instructions: "Summarize", trigger: :outlook)
    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") { json value: [ mail("M1", "Invoice", 1.minute.from_now.utc.iso8601, "x") ] }
    accounts(:acme).credit_grants.update_all(remaining: 0)

    assert_no_difference -> { agent.runs.count } do
      agent.poll
    end
    assert accounts(:acme).reload.credits_exhausted_notified_at.present?
  end

  private
    def mail(id, subject, received, body, attachments: false)
      { id: id, subject: subject, receivedDateTime: received, hasAttachments: attachments, webLink: "https://outlook.office.com/#{id}",
        from: { emailAddress: { name: "Supplier", address: "accounting@supplier.example" } }, toRecipients: [ { emailAddress: { address: "amy@acme.example" } } ],
        body: { contentType: "text", content: body } }
    end

    def post(id, created, author, html)
      { id: id, messageType: "message", createdDateTime: created, webUrl: "https://teams.microsoft.com/#{id}",
        from: { user: { displayName: author } }, body: { contentType: "html", content: html } }
    end

    def json(body)
      [ 200, { "Content-Type" => "application/json" }, body.to_json ]
    end
end
