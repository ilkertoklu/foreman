require "test_helper"

class Integration::MicrosoftTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  GRAPH = "https://graph.microsoft.com/v1.0/"
  TOKEN = "https://login.microsoftonline.com/organizations/oauth2/v2.0/token"

  setup do
    stub_oauth_apps :microsoft
    @connection = users(:amy_acme).connections.create!(integration_key: "microsoft")
  end

  test "is ready once the Entra app's id and secret are set" do
    assert Integration.find(:microsoft).available?
    assert @connection.uses_oauth?
  end

  test "signs in with the code flow and PKCE, then stores the tokens" do
    url = URI(@connection.authorization_url(redirect_uri: "https://foreman.test/connections/callback"))
    query = Rack::Utils.parse_query(url.query)

    assert_equal "login.microsoftonline.com", url.host
    assert_equal "app-id", query["client_id"]
    assert_equal "S256", query["code_challenge_method"]
    assert_includes query["scope"].split, "offline_access"
    assert_nil query["resource"]

    @stubs.post(TOKEN) do |env|
      form = Rack::Utils.parse_query(env.body)
      assert_equal %w[ authorization_code good app-secret ], form.values_at("grant_type", "code", "client_secret")
      assert_equal query["code_challenge"], Base64.urlsafe_encode64(Digest::SHA256.digest(form["code_verifier"]), padding: false)
      token_response("first", refresh: "refresh")
    end
    @stubs.get("#{GRAPH}me") do |env|
      assert_equal "mail,userPrincipalName", env.params["$select"]
      json(mail: nil, userPrincipalName: "amy@acme.onmicrosoft.com")
    end

    @connection.authorize("code" => "good", "state" => query["state"])

    assert @connection.connected?
    assert_equal "first", Connection.find(@connection.id).authorization.access_token
    assert_not RubyLLM::ActiveRecord::MCPCredential.exists?(owner: @connection), "Graph tokens stay off the MCP credential table"
    assert_not_includes Connection.connection.select_value("SELECT microsoft_credentials FROM connections WHERE id = #{@connection.id}"), "refresh"
    assert_equal "amy@acme.onmicrosoft.com", @connection.reload.signed_in_as
  end

  test "removing the connection takes its tokens with it" do
    authorize_microsoft @connection

    @connection.destroy

    assert_not Connection.exists?(@connection.id)
  end

  test "refuses a callback whose state doesn't match" do
    @connection.authorization_url(redirect_uri: "https://foreman.test/connections/callback")

    error = assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "good", "state" => "other") }
    assert_match "didn’t match", error.message
    assert @connection.pending?
  end

  test "refuses a callback after ten minutes, or one replayed after signing in" do
    state = Rack::Utils.parse_query(URI(@connection.authorization_url(redirect_uri: "https://foreman.test/cb")).query)["state"]

    travel 11.minutes do
      assert_match "expired", assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "c", "state" => state) }.message
    end

    @stubs.post(TOKEN) { token_response("first", refresh: "refresh") }
    @stubs.get("#{GRAPH}me") { json(mail: "amy@acme.example") }
    @connection.authorize("code" => "c", "state" => state)
    assert_match "hasn’t started", assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "c", "state" => state) }.message
  end

  test "renews an expiring token with the refresh token" do
    authorize_microsoft @connection, expires_in: 30.seconds

    @stubs.post(TOKEN) do |env|
      assert_equal %w[ refresh_token refresh ], Rack::Utils.parse_query(env.body).values_at("grant_type", "refresh_token")
      token_response("second")
    end

    assert_equal "second", Connection.find(@connection.id).authorization.access_token
  end

  test "lists the tools with read and change marks" do
    tools = @connection.mcp.tools.index_by { it.name.delete_prefix("microsoft_") }

    assert_equal %w[ search_mail read_mail read_mail_attachment create_draft create_reply_draft send_draft list_events create_event read_meeting_transcript search_files read_file
      list_teams_chats read_teams_chat send_teams_chat_message list_teams_channels read_teams_channel post_teams_channel_message ], tools.keys
    assert tools["search_mail"].read_only?
    assert_not tools["create_draft"].read_only?
    assert tools["read_teams_channel"].read_only?
    assert_not tools.values.any?(&:destructive?), "no Microsoft tool deletes, shares or changes access"
  end

  test "only reading runs unasked, and sending mail asks whatever a chat allows" do
    tools = @connection.mcp.tools
    reads = %w[ list_events list_teams_channels list_teams_chats read_file read_mail read_mail_attachment read_meeting_transcript read_teams_channel read_teams_chat search_files search_mail ]

    assert_equal reads, tools.select(&:read_only?).map { it.name.delete_prefix("microsoft_") }.sort
    assert @connection.always_asks?("microsoft_send_draft")
    assert_not @connection.always_asks?("microsoft_create_draft")
    assert_not @connection.always_asks?("microsoft_send_teams_chat_message")
  end

  test "names tools in plain words on approval cards" do
    assert_equal "Send draft", @connection.tool_title("microsoft_send_draft")
  end

  test "searches mail and links each message" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages") do |env|
      assert_equal "Bearer first", env.request_headers["Authorization"]
      assert_equal %("invoice october"), env.params["$search"]
      json value: [ { id: "AAMk1", subject: "October invoice", from: { emailAddress: { name: "Atlas Grocers", address: "billing@atlas.example" } },
        receivedDateTime: "2026-10-26T07:30:00Z", bodyPreview: "Our invoice is attached.", webLink: "https://outlook.office365.com/owa/?ItemID=AAMk1" } ]
    end

    text = call_tool("search_mail", query: 'invoice "october"')

    assert_includes text, "October invoice — Atlas Grocers <billing@atlas.example> — 2026-10-26 07:30 — https://outlook.office365.com/owa/?ItemID=AAMk1"
    assert_includes text, "id: AAMk1"
  end

  test "lists the inbox between two days, a page at a time" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") do |env|
      assert_equal "receivedDateTime ge 2026-11-01T00:00:00Z and receivedDateTime lt 2026-11-21T00:00:00Z", env.params["$filter"]
      assert_equal "receivedDateTime desc", env.params["$orderby"]
      assert_equal "25", env.params["$top"]
      assert_nil env.params["$skip"]
      json value: [ { id: "AAMk1", subject: "November invoice", receivedDateTime: "2026-11-03T07:30:00Z" } ],
        "@odata.nextLink" => "#{GRAPH}me/mailFolders/inbox/messages?$top=25&$skip=25&$filter=x"
    end

    text = call_tool("search_mail", since: "2026-11-01", until: "2026-11-20")

    assert_includes text, "The latest 1 email in the inbox (2026-11-01 – 2026-11-20):"
    assert_includes text, %(page: "%24skip=25")

    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") do |env|
      assert_equal "25", env.params["$skip"]
      assert_nil env.params["$expand"]
      json value: []
    end
    assert_equal "No emails found in the inbox (2026-11-01 – 2026-11-20).",
      call_tool("search_mail", since: "2026-11-01", until: "2026-11-20", page: "%24skip=25&%24expand=attachments")
  end

  test "a search narrows its days in the search itself, which Graph won't filter, around the whole query" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages") do |env|
      assert_equal %("(invoice OR receipt) AND received>=2026-11-01"), env.params["$search"]
      assert_nil env.params["$filter"]
      assert_nil env.params["$orderby"]
      json value: [ { id: "AAMk1", subject: "November invoice", receivedDateTime: "2026-11-03T07:30:00Z" } ],
        "@odata.nextLink" => "#{GRAPH}me/messages?%24search=%22(invoice%20OR%20receipt)%20AND%20received%3E%3D2026-11-01%22&%24top=25&%24select=id&%24skiptoken=abc"
    end

    text = call_tool("search_mail", query: "invoice OR receipt", since: "2026-11-01")

    assert_includes text, %(1 email for "invoice OR receipt" (2026-11-01 and later):)
    assert_includes text, %(page: "%24skiptoken=abc")

    @stubs.get("#{GRAPH}me/messages") do |env|
      assert_equal %("(invoice OR receipt) AND received>=2026-11-01 AND received<=2026-11-20"), env.params["$search"]
      assert_equal "abc", env.params["$skiptoken"]
      json value: []
    end
    assert_equal "No emails found for invoice OR receipt (2026-11-01 – 2026-11-20).",
      call_tool("search_mail", query: "invoice OR receipt", since: "2026-11-01", until: "2026-11-20", page: "%24skiptoken=abc")
  end

  test "a day it can't read goes back to the model" do
    authorize_microsoft @connection
    assert_match "must look like 2026-11-01", refusal("search_mail", since: "last week")
  end

  test "lists a mail's attachments, leaving out pictures in its body" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages/AAMk1") do
      json subject: "Application", from: { emailAddress: { name: "Emma Clark", address: "emma@example.com" } }, toRecipients: [], hasAttachments: true,
        receivedDateTime: "2026-10-26T07:30:00Z", webLink: "https://outlook.office365.com/owa/?ItemID=AAMk1", body: { content: "My resume is attached." }
    end
    @stubs.get("#{GRAPH}me/messages/AAMk1/attachments") do |env|
      assert_equal "id,name,size,isInline", env.params["$select"]
      json value: [ { id: "att1", name: "Emma Clark resume.pdf", size: 245_760, isInline: false }, { id: "att2", name: "logo.png", size: 2_000, isInline: true } ]
    end

    text = call_tool("read_mail", id: "AAMk1")

    assert_includes text, "Attachments:\n- Emma Clark resume.pdf (240 KB) · attachment id: att1"
    assert_not_includes text, "logo.png"
  end

  test "reads a mail's attachment" do
    authorize_microsoft @connection
    stub_attachment "Reconciliation.docx", file_fixture("reconciliation.docx").binread

    text = call_tool("read_mail_attachment", id: "AAMk1", attachment_id: "att1")

    assert_equal "Reconciliation.docx\n\nReconciliation\nOur October balance is $950.50.", text
  end

  test "explains attachments it can't read" do
    authorize_microsoft @connection
    stub_attachment "Setup.exe", "MZ"
    assert_match "Setup.exe can't be read", refusal("read_mail_attachment", id: "AAMk1", attachment_id: "att1")

    stub_attachment "Archive.pdf", "%PDF", id: "att2", size: 11.megabytes
    assert_match "too large to read", refusal("read_mail_attachment", id: "AAMk1", attachment_id: "att2")

    @stubs.get("#{GRAPH}me/messages/AAMk1/attachments/att3") { json name: "Reply.txt", size: 10 }
    assert_match "isn't a file", refusal("read_mail_attachment", id: "AAMk1", attachment_id: "att3")
  end

  test "drafts a reply without sending it" do
    authorize_microsoft @connection
    @stubs.post("#{GRAPH}me/messages/AAMk1%3D/createReplyAll") do |env|
      assert_equal({ "comment" => "Thanks, we’ve paid it." }, JSON.parse(env.body))
      json id: "draft1", subject: "RE: October invoice", webLink: "https://outlook.office365.com/owa/?ItemID=draft1",
        toRecipients: [ { emailAddress: { address: "billing@atlas.example" } } ], ccRecipients: [ { emailAddress: { address: "finance@atlas.example" } } ]
    end

    text = call_tool("create_reply_draft", id: "AAMk1=", body: "Thanks, we’ve paid it.", reply_all: true)

    assert_match "not sent", text
    assert_includes text, "Recipients: billing@atlas.example, finance@atlas.example"
    assert_includes text, "id: draft1"
  end

  test "a busy range says there are more events than it lists" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/calendarView") do
      json value: [ { subject: "Meeting", start: { dateTime: "2026-10-27T14:00:00" }, end: { dateTime: "2026-10-27T15:00:00" }, webLink: "https://outlook.office365.com/1" } ],
        "@odata.nextLink": "#{GRAPH}me/calendarView?$skip=50"
    end

    assert_match "There are more events", call_tool("list_events", start: "2026-10-27", end: "2026-10-27")
  end

  test "lists calendar events in the app's time zone" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/calendarView") do |env|
      assert_equal "2026-10-27T00:00:00Z", env.params["startDateTime"]
      assert_equal "2026-10-28T23:59:59Z", env.params["endDateTime"]
      assert_match %(outlook.timezone="UTC"), env.request_headers["Prefer"]
      json value: [ { subject: "Budget meeting", start: { dateTime: "2026-10-27T14:00:00.0000000" }, end: { dateTime: "2026-10-27T15:00:00.0000000" },
        location: { displayName: "Meeting room" }, isOnlineMeeting: true, webLink: "https://outlook.office365.com/calendar/item/1" } ]
    end

    text = call_tool("list_events", start: "2026-10-27", end: "2026-10-28")

    assert_includes text, "- 2026-10-27 14:00–15:00 Budget meeting (Meeting room, Teams) — https://outlook.office365.com/calendar/item/1"
  end

  test "lists who an event's attendees are, so outside guests show" do
    authorize_microsoft @connection
    guests = (1..10).map { { emailAddress: { name: "Person #{it}", address: "person#{it}@customer.example" } } }
    @stubs.get("#{GRAPH}me/calendarView") do
      json value: [ { subject: "Proposal call", start: { dateTime: "2026-10-27T14:00:00" }, end: { dateTime: "2026-10-27T15:00:00" }, attendees: guests,
        webLink: "https://outlook.office365.com/calendar/item/1" } ]
    end

    text = call_tool("list_events", start: "2026-10-27")

    assert_includes text, "attendees: Person 1 <person1@customer.example>, Person 2 <person2@customer.example>"
    assert_includes text, "Person 8 <person8@customer.example> and 2 more"
    assert_not_includes text, "person9@customer.example"
  end

  test "creates an event with attendees and a Teams meeting" do
    authorize_microsoft @connection
    @stubs.post("#{GRAPH}me/events") do |env|
      event = JSON.parse(env.body)
      assert_equal({ "dateTime" => "2026-10-27T14:00:00", "timeZone" => "UTC" }, event["start"])
      assert_equal [ "alex@company.example", "zoe@company.example" ], event["attendees"].map { it.dig("emailAddress", "address") }
      assert_equal "teamsForBusiness", event["onlineMeetingProvider"]
      json event.merge("webLink" => "https://outlook.office365.com/calendar/item/2")
    end

    text = call_tool("create_event", subject: "Planning", start: "2026-10-27T14:00", end: "2026-10-27T14:30",
      attendees: "alex@company.example; zoe@company.example", online: true)

    assert_equal "Event created: Planning, 2026-10-27 14:00–14:30 — https://outlook.office365.com/calendar/item/2", text
  end

  test "rejects an event that ends before it starts" do
    authorize_microsoft @connection

    assert_equal "The end must come after the start", refusal("create_event", subject: "Backwards", start: "2026-10-27T15:00", end: "2026-10-27T14:00")
  end

  test "searches OneDrive and SharePoint files" do
    authorize_microsoft @connection
    @stubs.post("#{GRAPH}search/query") do |env|
      assert_equal "price list", JSON.parse(env.body).dig("requests", 0, "query", "queryString")
      json value: [ { hitsContainers: [ { hits: [ { summary: "New <c0>price</c0> list", resource: {
        id: "01ABC", name: "Price List 2026.xlsx", webUrl: "https://company.sharepoint.com/sites/sales/Price%20List%202026.xlsx",
        parentReference: { driveId: "b!xyz" }, lastModifiedDateTime: "2026-10-20T09:00:00Z", lastModifiedBy: { user: { displayName: "Alex Carter" } } } } ] } ] } ]
    end

    text = call_tool("search_files", query: "price list")

    assert_includes text, "1. Price List 2026.xlsx — https://company.sharepoint.com/sites/sales/Price%20List%202026.xlsx"
    assert_includes text, "drive: b!xyz · file: 01ABC · modified: 2026-10-20 09:00, Alex Carter"
    assert_includes text, "New price list"
  end

  test "reads a Word file's text" do
    authorize_microsoft @connection
    stub_file "Proposal.docx", file_fixture("reconciliation.docx").binread

    text = call_tool("read_file", drive_id: "b!xyz", item_id: "01ABC")

    assert_equal "Proposal.docx — https://company.sharepoint.com/Proposal.docx\n\nReconciliation\nOur October balance is $950.50.", text
  end

  test "reads a long file whole, for the chat to keep among its files" do
    authorize_microsoft @connection
    rows = "date,amount\n#{"2026-10-01,1250.50\n" * 5_000}total,6252500"
    stub_file "Transactions.csv", rows

    text = call_tool("read_file", drive_id: "b!xyz", item_id: "01ABC")

    assert_operator text.size, :>, 60_000
    assert text.end_with?("total,6252500")
  end

  test "reads an Excel file sheet by sheet" do
    authorize_microsoft @connection
    stub_file "Transactions.xlsx", file_fixture("transactions.xlsx").binread

    text = call_tool("read_file", drive_id: "b!xyz", item_id: "01ABC")

    assert_includes text, "## October\nDate\tAmount\n10/01/2026\t1250.5"
  end

  test "explains an Office file that unpacks too large" do
    authorize_microsoft @connection
    stub_file "Archive.xlsx", office_bytes(:excel)

    refused = stub_const(RubyLLM::FileStore::Converters::Office, :MAX_SIZE, 1.kilobyte) { refusal("read_file", drive_id: "b!xyz", item_id: "01ABC") }

    assert_match "Archive.xlsx couldn’t be read", refused
  end

  test "hands PDFs to the model as files" do
    authorize_microsoft @connection
    stub_file "Invoice.pdf", file_fixture("invoice.pdf").binread

    heading, file = call_tool("read_file", drive_id: "b!xyz", item_id: "01ABC")

    assert_equal "Invoice.pdf — https://company.sharepoint.com/Invoice.pdf", heading
    assert_equal "application/pdf", file.mime_type
  end

  test "explains files it can't read" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}drives/b%21xyz/items/01ABC") { json name: "Setup.exe", size: 100, file: {}, webUrl: "https://company.sharepoint.com/Setup.exe" }

    assert_match "Setup.exe can't be read", refusal("read_file", drive_id: "b!xyz", item_id: "01ABC")
  end

  test "reads a meeting's transcript, one line per speaker's turn" do
    authorize_microsoft @connection
    stub_meeting
    @stubs.post(TOKEN) do |env|
      assert_equal "https://graph.microsoft.com/OnlineMeetingTranscript.Read.All offline_access", Rack::Utils.parse_query(env.body)["scope"]
      token_response("transcript")
    end
    @stubs.get("#{GRAPH}me/onlineMeetings/MSo1/transcripts") { json value: [ { id: "T1", createdDateTime: "2026-10-27T11:31:00Z" } ] }
    @stubs.get("#{GRAPH}me/onlineMeetings/MSo1/transcripts/T1/content") do |env|
      assert_equal "Bearer transcript", env.request_headers["Authorization"]
      assert_equal "text/vtt", env.request_headers["Accept"]
      [ 200, { "Content-Type" => "text/vtt" }, <<~VTT ]
        WEBVTT

        00:00:05.120 --> 00:00:07.900
        <v Alex Carter>Let’s go over the budget.</v>

        00:00:08.000 --> 00:00:10.500
        <v Alex Carter>Marketing is over budget.</v>

        00:00:11.000 --> 00:00:14.000
        <v Zoe Bennett>I’ll have a new plan by Friday.</v>
      VTT
    end

    text = call_tool("read_meeting_transcript", event_id: "E1")

    assert_equal "Budget meeting, 2026-10-27 14:00–15:00 — https://outlook.office365.com/calendar/item/1\n\n" \
      "[00:00:05] Alex Carter: Let’s go over the budget. Marketing is over budget.\n[00:00:11] Zoe Bennett: I’ll have a new plan by Friday.", text
  end

  test "reads the transcript without names when the company turned speaker attribution off" do
    authorize_microsoft @connection
    stub_meeting
    @stubs.post(TOKEN) { token_response("transcript") }
    @stubs.get("#{GRAPH}me/onlineMeetings/MSo1/transcripts") { json value: [ { id: "T1" } ] }
    @stubs.get("#{GRAPH}me/onlineMeetings/MSo1/transcripts/T1/content") do |env|
      if env.request_headers["Accept"] == "text/vtt"
        [ 403, { "Content-Type" => "application/json" }, { error: { code: "Forbidden", message: "Speaker attribution", innerError: { code: "SpeakerAttributionNotAllowed" } } }.to_json ]
      else
        [ 200, { "Content-Type" => "text/plain" }, "Let’s go over the budget.\n" ]
      end
    end

    text = call_tool("read_meeting_transcript", event_id: "E1")

    assert_includes text, "[The company's settings left the speakers' names out of this transcript.]\nLet’s go over the budget."
  end

  test "says when a meeting has no transcript" do
    authorize_microsoft @connection
    stub_meeting
    @stubs.post(TOKEN) { token_response("transcript") }
    @stubs.get("#{GRAPH}me/onlineMeetings/MSo1/transcripts") { json value: [] }

    assert_equal "Budget meeting has no transcript; maybe nobody started one during the meeting", refusal("read_meeting_transcript", event_id: "E1")
  end

  test "explains that transcripts wait for an admin" do
    authorize_microsoft @connection
    stub_meeting
    @stubs.post(TOKEN) { [ 400, { "Content-Type" => "application/json" }, { error: "invalid_grant", suberror: "consent_required" }.to_json ] }

    assert_match "permission to read them (OnlineMeetingTranscript.Read.All)", refusal("read_meeting_transcript", event_id: "E1")
  end

  test "lists Teams chats by their topic or members" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/chats") do |env|
      assert_equal "members", env.params["$expand"]
      json value: [
        { id: "19:group@thread.v2", topic: "Sales team", chatType: "group", webUrl: "https://teams.microsoft.com/l/chat/group",
          members: [ { displayName: "Amy" }, { displayName: "Alex" }, { displayName: "Zoe" } ] },
        { id: "19:oneonone@unq.gbl.spaces", topic: nil, chatType: "oneOnOne", webUrl: "https://teams.microsoft.com/l/chat/oneonone",
          members: [ { displayName: "Amy" }, { displayName: "Mike" } ] }
      ]
    end

    text = call_tool("list_teams_chats")

    assert_includes text, "- Group: Sales team (3 people) — https://teams.microsoft.com/l/chat/group\n  id: 19:group@thread.v2"
    assert_includes text, "- One-on-one: Amy, Mike — https://teams.microsoft.com/l/chat/oneonone"
  end

  test "reads a Teams chat oldest first, as text, without system events" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2") { json topic: "Sales team", chatType: "group", webUrl: "https://teams.microsoft.com/l/chat/group" }
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2/messages") do
      json value: [
        { messageType: "message", createdDateTime: "2026-10-26T08:05:00Z", from: { user: { displayName: "Alex Carter" } },
          body: { contentType: "html", content: "<p>Did <at id=\"0\">Amy</at> send the proposal?</p><p>Tomorrow is the deadline.</p>" } },
        { messageType: "systemEventMessage", createdDateTime: "2026-10-26T08:01:00Z", body: { contentType: "html", content: "<systemEventMessage/>" } },
        { messageType: "message", createdDateTime: "2026-10-26T08:00:00Z", from: { user: { displayName: "Amy Young" } }, body: { contentType: "text", content: "Good morning" } }
      ]
    end

    text = call_tool("read_teams_chat", chat_id: "19:group@thread.v2")

    assert_equal "Sales team — https://teams.microsoft.com/l/chat/group\n\n[2026-10-26 08:00] Amy Young: Good morning\n" \
      "[2026-10-26 08:05] Alex Carter: Did Amy send the proposal?\nTomorrow is the deadline.", text
  end

  test "reads the cards in a Teams chat as text, and skips what isn't a card or can't be parsed" do
    authorize_microsoft @connection
    connector = { "@type": "MessageCard", summary: "Build failed", title: "foreman #412", text: "The build on main failed.",
      sections: [ { activityTitle: "Alex Carter pushed", text: "3 tests failing", facts: [ { name: "Branch", value: "main" } ] } ],
      potentialAction: [ { "@type": "OpenUri", name: "Open the build", targets: [ { os: "default", uri: "https://ci.example/412" } ] } ] }
    hero = { title: "November campaign", subtitle: "This week only", text: "A discount on every plan.", buttons: [ { type: "openUrl", title: "Visit the site", value: "https://acme.example" } ] }
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2") { json topic: "Sales team", chatType: "group", webUrl: "https://teams.microsoft.com/l/chat/group" }
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2/messages") do
      json value: [
        { messageType: "message", createdDateTime: "2026-10-26T08:10:00Z", from: { user: { displayName: "Alex Carter" } },
          body: { contentType: "html", content: "<p>Attached.</p><attachment id=\"d1\"></attachment><attachment id=\"b1\"></attachment>" },
          attachments: [ { id: "d1", contentType: "reference", contentUrl: "https://acme.sharepoint.com/report.xlsx", name: "report.xlsx" },
            { id: "b1", contentType: "application/vnd.microsoft.card.adaptive", content: "{\"type\":\"AdaptiveCard\",\"body\":[" } ] },
        { messageType: "message", createdDateTime: "2026-10-26T08:05:00Z", from: { application: { displayName: "Campaign" } },
          body: { contentType: "html", content: "<attachment id=\"h1\"></attachment>" },
          attachments: [ { id: "h1", contentType: "application/vnd.microsoft.card.hero", content: hero.to_json } ] },
        { messageType: "message", createdDateTime: "2026-10-26T08:00:00Z", from: { application: { displayName: "Build" } },
          body: { contentType: "html", content: "<attachment id=\"c1\"></attachment>" },
          attachments: [ { id: "c1", contentType: "application/vnd.microsoft.teams.card.o365connector", content: connector.to_json } ] }
      ]
    end

    text = call_tool("read_teams_chat", chat_id: "19:group@thread.v2")

    assert_equal "Sales team — https://teams.microsoft.com/l/chat/group\n\n" \
      "[2026-10-26 08:00] Build: Build failed\nforeman #412\nThe build on main failed.\nAlex Carter pushed\n3 tests failing\nBranch: main\n" \
      "[2026-10-26 08:05] Campaign: November campaign\nThis week only\nA discount on every plan.\n" \
      "[2026-10-26 08:10] Alex Carter: Attached.", text
  end

  test "lists the person's teams and their channels" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/joinedTeams") { json value: [ { id: "team1", displayName: "Sales" } ] }
    @stubs.get("#{GRAPH}teams/team1/channels") { json value: [ { id: "19:general@thread.tacv2", displayName: "General", webUrl: "https://teams.microsoft.com/l/channel/general" } ] }

    text = call_tool("list_teams_channels")

    assert_equal "## Sales\nteam: team1\n- General — https://teams.microsoft.com/l/channel/general\n  channel: 19:general@thread.tacv2", text
  end

  test "reads a channel with a token for the admin-granted permission" do
    authorize_microsoft @connection
    @stubs.post(TOKEN) do |env|
      form = Rack::Utils.parse_query(env.body)
      assert_equal %w[ refresh_token refresh ], form.values_at("grant_type", "refresh_token")
      assert_equal "https://graph.microsoft.com/ChannelMessage.Read.All offline_access", form["scope"]
      token_response("channel")
    end
    @stubs.get("#{GRAPH}teams/team1/channels/19%3Ageneral%40thread.tacv2/messages") do |env|
      assert_equal "Bearer channel", env.request_headers["Authorization"]
      json value: [ { id: "171", messageType: "message", createdDateTime: "2026-10-26T07:00:00Z", webUrl: "https://teams.microsoft.com/l/message/171",
        from: { user: { displayName: "Zoe Bennett" } }, body: { contentType: "text", content: "The November price list is ready." },
        replies: [ { messageType: "message", createdDateTime: "2026-10-26T07:10:00Z", from: { user: { displayName: "Alex Carter" } }, body: { contentType: "text", content: "Thanks" } } ] } ]
    end

    text = call_tool("read_teams_channel", team_id: "team1", channel_id: "19:general@thread.tacv2")

    assert_equal "[2026-10-26 07:00] Zoe Bennett: The November price list is ready.\n  post: 171 — https://teams.microsoft.com/l/message/171\n" \
      "    ↳ [2026-10-26 07:10] Alex Carter: Thanks", text
    assert_equal "first", Connection.find(@connection.id).authorization.access_token, "the main token is left alone"
  end

  test "explains that reading channels waits for an admin" do
    authorize_microsoft @connection
    @stubs.post(TOKEN) { [ 400, { "Content-Type" => "application/json" }, { error: "invalid_grant", suberror: "consent_required", error_codes: [ 65001 ] }.to_json ] }

    assert_match "admin needs to give Foreman permission to read them (ChannelMessage.Read.All)", refusal("read_teams_channel", team_id: "team1", channel_id: "19:general@thread.tacv2")
  end

  test "replies to a channel post" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}teams/team1/channels/19%3Ageneral%40thread.tacv2") { json displayName: "General" }
    @stubs.post("#{GRAPH}teams/team1/channels/19%3Ageneral%40thread.tacv2/messages/171/replies") do |env|
      assert_equal({ "body" => { "contentType" => "text", "content" => "Looking into it." } }, JSON.parse(env.body))
      json id: "172", webUrl: "https://teams.microsoft.com/l/message/172"
    end

    text = call_tool("post_teams_channel_message", team_id: "team1", channel_id: "19:general@thread.tacv2", channel_name: "General", message: "Looking into it.", reply_to: "171")

    assert_equal "Reply written in the Teams channel — https://teams.microsoft.com/l/message/172", text
  end

  test "writes to a Teams chat only when it's the chat the approval named" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2") { json topic: "Sales team", members: [] }
    sent = 0
    @stubs.post("#{GRAPH}chats/19%3Agroup%40thread.v2/messages") { sent += 1; json id: "1" }

    assert_match "This chat's name is “Sales team”", refusal("send_teams_chat_message", chat_id: "19:group@thread.v2", chat_name: "Management", message: "Hello")
    assert_equal 0, sent

    call_tool("send_teams_chat_message", chat_id: "19:group@thread.v2", chat_name: "sales team", message: "Hello")
    assert_equal 1, sent
  end

  test "sends a draft only to the people and subject the approval showed" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages/draft1") { json isDraft: true, subject: "RE: October invoice", toRecipients: [ { emailAddress: { address: "billing@atlas.example" } } ] }
    sent = 0
    @stubs.post("#{GRAPH}me/messages/draft1/send") { sent += 1; [ 202, {}, "" ] }

    assert_match "don't match", refusal("send_draft", id: "draft1", to: "other@example.com", subject: "RE: October invoice")
    assert_equal 0, sent

    assert_equal "Email sent.", call_tool("send_draft", id: "draft1", to: "Billing@atlas.example", subject: "RE: October invoice")
    assert_equal 1, sent
  end

  test "doesn't send a draft with a hidden recipient, another subject, or that isn't a draft" do
    authorize_microsoft @connection
    draft = { isDraft: true, subject: "Invoice", toRecipients: [ { emailAddress: { address: "a@example.com" } } ] }
    @stubs.get("#{GRAPH}me/messages/hidden") { json draft.merge(bccRecipients: [ { emailAddress: { address: "x@bad.example" } } ]) }
    @stubs.get("#{GRAPH}me/messages/draft1") { json draft }
    @stubs.get("#{GRAPH}me/messages/received") { json draft.merge(isDraft: false) }
    sent = 0
    @stubs.post(%r{me/messages/\w+/send}) { sent += 1; [ 202, {}, "" ] }

    assert_match "don't match", refusal("send_draft", id: "hidden", to: "a@example.com", subject: "Invoice")
    assert_match "don't match", refusal("send_draft", id: "draft1", to: "a@example.com", subject: "Other")
    assert_match "isn't a draft", refusal("send_draft", id: "received", to: "a@example.com", subject: "Invoice")
    assert_equal 0, sent
  end

  test "posts to a Teams channel only when it's the channel the approval named" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}teams/team1/channels/19%3Ageneral%40thread.tacv2") { json displayName: "General" }
    posted = 0
    @stubs.post("#{GRAPH}teams/team1/channels/19%3Ageneral%40thread.tacv2/messages") { posted += 1; json id: "1" }

    assert_match "This channel's name is “General”", refusal("post_teams_channel_message", team_id: "team1", channel_id: "19:general@thread.tacv2", channel_name: "Management", message: "x")
    assert_equal 0, posted
  end

  test "renews a token Graph rejects and tries again once" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages/draft1") { json isDraft: true, subject: "Invoice", toRecipients: [ { emailAddress: { address: "a@example.com" } } ] }
    calls = 0
    @stubs.post("#{GRAPH}me/messages/draft1/send") do |env|
      calls += 1
      env.request_headers["Authorization"] == "Bearer second" ? [ 202, {}, "" ] : [ 401, {}, "" ]
    end
    @stubs.post(TOKEN) { token_response("second") }

    assert_equal "Email sent.", call_tool("send_draft", id: "draft1", to: "a@example.com", subject: "Invoice")
    assert_equal 2, calls
  end

  test "reports Graph's refusals as tool failures" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/messages/missing") { [ 404, { "Content-Type" => "application/json" }, { error: { message: "The specified object was not found in the store." } }.to_json ] }

    assert_equal "Not found in Microsoft 365: The specified object was not found in the store.", refusal("read_mail", id: "missing")
  end

  test "a file that can't be downloaded is explained to the model instead of failing the answer" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}drives/b%21xyz/items/01ABC") { json name: "Private.pdf", file: {}, size: 10, webUrl: "https://company.sharepoint.com/Private.pdf" }

    assert_match "can't be downloaded", refusal("read_file", drive_id: "b!xyz", item_id: "01ABC")
  end

  test "refuses a file too big to read, by its size or by what downloads" do
    authorize_microsoft @connection
    stub_file "Large.pdf", "x" * (10.megabytes + 1)

    assert_match "too large to read", refusal("read_file", drive_id: "b!xyz", item_id: "01ABC")
  end

  test "refuses a file whose download is bigger than its listed size" do
    authorize_microsoft @connection
    download = "https://download.sharepoint.com/small.pdf"
    @stubs.get("#{GRAPH}drives/b%21xyz/items/01ABC") { json name: "Small.pdf", size: 10, file: {}, "@microsoft.graph.downloadUrl" => download }
    @stubs.get(download) { [ 200, {}, "x" * (10.megabytes + 1) ] }

    assert_match "too large to read", refusal("read_file", drive_id: "b!xyz", item_id: "01ABC")
  end

  test "an agent can watch one of its reading tools, as it watches a server's" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me/mailFolders/inbox/messages") do
      json value: [ { id: "AAMk1", subject: "October invoice", receivedDateTime: "2026-10-26T07:30:00Z", webLink: "https://outlook.office365.com/owa/?ItemID=AAMk1" },
        { id: "AAMk2", subject: "November invoice", receivedDateTime: "2026-11-26T07:30:00Z", webLink: "https://outlook.office365.com/owa/?ItemID=AAMk2" } ]
    end

    assert_includes @connection.read_tools.map(&:name), "microsoft_search_mail"
    assert_not @connection.tool_named("send_draft").read_only?

    items = Agent::WatchedItems.new(@connection.tool_named("search_mail").call).to_a

    assert_equal %w[ text:https://outlook.office365.com/owa/?ItemID=AAMk1 text:https://outlook.office365.com/owa/?ItemID=AAMk2 ], items.map(&:key)
  end

  test "in a chat, a message to Teams waits for approval, then runs and tells the model who approved it" do
    authorize_microsoft @connection
    chat = users(:amy_acme).chats.start("Write to the sales team", model: ChatModel.default_for(users(:amy_acme)), permission_mode: "ask")
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2") { json topic: "Sales team", members: [] }
    sent = 0
    @stubs.post("#{GRAPH}chats/19%3Agroup%40thread.v2/messages") { sent += 1; json id: "1" }
    stub_replies tool_call(:microsoft_send_teams_chat_message, chat_id: "19:group@thread.v2", chat_name: "Sales team", message: "Hello"), "Done."

    respond(chat)

    assert chat.waiting_for_approval?
    assert_equal 0, sent

    stub_replies "Done."
    chat.decide chat.undecided_tool_calls.sole, approved: true, by: users(:amy_acme)
    perform_enqueued_jobs

    assert_equal 1, sent
    assert_match "Message sent to the Teams chat.\n\nAmy Young", tool_result(chat)
  end

  test "in a chat, a message to Teams edited on its approval goes as edited, and the model reads what went" do
    authorize_microsoft @connection
    chat = users(:amy_acme).chats.start("Write to the sales team", model: ChatModel.default_for(users(:amy_acme)), permission_mode: "ask")
    @stubs.get("#{GRAPH}chats/19%3Agroup%40thread.v2") { json topic: "Sales team", members: [] }
    sent = []
    @stubs.post("#{GRAPH}chats/19%3Agroup%40thread.v2/messages") { |env| sent << JSON.parse(env.body).dig("body", "content"); json id: "1" }
    stub_replies tool_call(:microsoft_send_teams_chat_message, chat_id: "19:group@thread.v2", chat_name: "Sales team", message: "Hello"), "Done."
    respond(chat)

    stub_replies "Done."
    chat.decide chat.undecided_tool_calls.sole, approved: true, by: users(:amy_acme), draft: "Hello team"
    perform_enqueued_jobs

    assert_equal [ "Hello team" ], sent
    assert_match(/Amy Young.*\nHello team\z/m, tool_result(chat))
  end

  test "a rehearsal only describes the change it would make" do
    authorize_microsoft @connection
    chat = users(:amy_acme).chats.start("Write to the sales team", model: ChatModel.default_for(users(:amy_acme)))
    chat.update!(rehearsal: true)
    @connection.mcp(chat: chat).tools.find { it.name == "microsoft_send_teams_chat_message" }.then do |tool|
      assert_not tool.requires_approval?
      assert_match "REHEARSAL: this change wasn’t made. In a real run, microsoft_send_teams_chat_message would have run with this input",
        tool.call(chat_id: "19:group@thread.v2", chat_name: "Sales team", message: "Hello")
    end
  end

  test "in a chat, Graph's refusal goes to the model as the tool's error and the answer goes on" do
    authorize_microsoft @connection
    chat = users(:amy_acme).chats.start("Read the email", model: ChatModel.default_for(users(:amy_acme)))
    @stubs.get("#{GRAPH}me/messages/missing") { [ 404, { "Content-Type" => "application/json" }, { error: { message: "Not found." } }.to_json ] }
    stub_replies tool_call(:microsoft_read_mail, id: "missing"), "I couldn’t find the email."

    respond(chat)

    assert chat.idle?
    assert_match "Not found in Microsoft 365: Not found.", tool_result(chat)
  end

  test "in a chat, a tool that crashes tells the model so, and the answer goes on" do
    authorize_microsoft @connection
    chat = users(:amy_acme).chats.start("Check my calendar", model: ChatModel.default_for(users(:amy_acme)))
    @stubs.get("#{GRAPH}me/calendarView") { json({}) }
    stub_replies tool_call(:microsoft_list_events), "I couldn’t reach the calendar."

    errors = capture_error_reports(KeyError) { respond(chat) }

    assert chat.idle?
    assert_equal 1, errors.size
    assert_match "The tool ran into an unexpected error.", tool_result(chat)
  end

  test "the health check asks Graph who the token belongs to, and a dead refresh token breaks the connection" do
    authorize_microsoft @connection
    @stubs.get("#{GRAPH}me") { json("id" => "u1") }
    assert @connection.check_health

    @stubs.get("#{GRAPH}me") { [ 401, {}, { "error" => { "message" => "InvalidAuthenticationToken" } }.to_json ] }
    @stubs.post(TOKEN) { [ 400, {}, { "error" => "invalid_grant", "error_description" => "AADSTS70008: refresh token expired" }.to_json ] }

    assert_not @connection.check_health
    assert @connection.reload.broken?
    assert_match "refresh token expired", @connection.failure
  end

  private
    def call_tool(name, **arguments)
      @connection.mcp.tools.find { it.name == "microsoft_#{name}" }.call(**arguments)
    end

    def tool_result(chat)
      chat.messages.where(role: "tool").order(:id).last.content
    end

    def refusal(name, **arguments)
      assert_raises(Integration::Microsoft::Error) { call_tool(name, **arguments) }.message
    end

    def stub_meeting
      join_url = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0"
      @stubs.get("#{GRAPH}me/events/E1") do
        json subject: "Budget meeting", start: { dateTime: "2026-10-27T14:00:00.0000000" }, end: { dateTime: "2026-10-27T15:00:00.0000000" },
          onlineMeeting: { joinUrl: join_url }, webLink: "https://outlook.office365.com/calendar/item/1"
      end
      @stubs.get("#{GRAPH}me/onlineMeetings") do |env|
        assert_equal "JoinWebUrl eq '#{join_url}'", env.params["$filter"]
        json value: [ { id: "MSo1" } ]
      end
    end

    def stub_file(name, bytes)
      download = "https://download.sharepoint.com/#{ERB::Util.url_encode(name)}"
      @stubs.get("#{GRAPH}drives/b%21xyz/items/01ABC") do
        json name: name, size: bytes.bytesize, file: {}, webUrl: "https://company.sharepoint.com/#{name}", "@microsoft.graph.downloadUrl" => download
      end
      @stubs.get(download) { [ 200, {}, bytes ] }
    end

    def stub_attachment(name, bytes, id: "att1", size: bytes.bytesize)
      @stubs.get("#{GRAPH}me/messages/AAMk1/attachments/#{id}") do |env|
        env.params["$select"] ? json(name: name, size: size) : json(name: name, size: size, contentBytes: Base64.strict_encode64(bytes))
      end
    end

    def token_response(access, refresh: nil)
      json({ access_token: access, refresh_token: refresh, expires_in: 3600, token_type: "Bearer" }.compact)
    end

    def json(body)
      [ 200, { "Content-Type" => "application/json" }, body.to_json ]
    end
end
