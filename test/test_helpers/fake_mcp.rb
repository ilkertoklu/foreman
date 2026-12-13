class FakeMCP
  class Error < RubyLLM::MCP::Error; end

  Tool = Data.define(:name, :title, :description, :parameters, :optional, :read_only, :destructive, :handler)

  attr_reader :calls, :responses

  def initialize
    @tools = {}
    @calls = []
    @questions = {}
  end

  def tool(name, description, parameters = {}, title: nil, optional: [], read_only: false, destructive: nil, &handler)
    @tools[name.to_s] = Tool.new(name: name.to_s, title:, description:, parameters:, optional: optional.map(&:to_s), read_only:, destructive:, handler:)
    self
  end

  def title_of(name)
    @tools[name.to_s]&.title
  end

  def call(name, arguments)
    @calls << { name:, arguments: }
    @tools.fetch(name).handler.call(arguments)
  end

  def request(message, version: nil, timeout: nil, headers: {})
    respond_to_message JSON.parse(JSON.generate(message))
  end

  def notify(*, **) = nil
  def cancel(*, **) = nil
  def close = nil

  def asking(name, description, questions, title: nil, read_only: true, destructive: nil, &handler)
    @questions[name.to_s] = questions.transform_keys(&:to_s)
    tool(name, description, {}, title:, read_only:, destructive:, &handler)
  end

  def self.company_tools
    new.tool("search_documents", "Searches company documents (Drive, Confluence).", { query: :string }, title: "Search documents", read_only: true) do |args|
      <<~TEXT
        3 documents found for "#{args["query"]}":
        1. 2026 Q3 Sales Report — https://drive.corp.example/docs/q3-sales — Revenue rose 18% over the previous quarter; e-commerce was the fastest-growing channel.
        2. Support Process Handbook — https://wiki.corp.example/support-process — First response target 2 hours, resolution target 24 hours.
        3. October Meeting Notes — https://drive.corp.example/docs/october-meeting — The new price list takes effect on November 1.
      TEXT
    end.tool("list_tickets", "Lists support tickets. status: open or closed.", { status: :string }, title: "List tickets", read_only: true) do |args|
      <<~TEXT
        #{args["status"] == "closed" ? "Closed" : "Open"} tickets (https://support.corp.example):
        - #1042 Invoice PDF won't open — Customer: Atlas Grocers — 2 days ago
        - #1045 Password reset email isn't arriving — Customer: Evergreen Textiles — 5 hours ago
        - #1047 Bulk product upload error — Customer: Metro Yards — 1 hour ago
      TEXT
    end.tool("create_ticket", "Opens a new support ticket.", { title: :string, body: :string }, title: "Open ticket", destructive: false) do |args|
      "Ticket #1048 opened: #{args["title"]} — https://support.corp.example/tickets/1048"
    end.tool("delete_ticket", "Permanently deletes a support ticket.", { number: :string }, title: "Delete ticket") do |args|
      "Ticket ##{args["number"].to_s.delete("#")} deleted."
    end
  end

  def self.gitlab
    Gitlab.new.server
  end

  class Gitlab
    PROJECT = "corp/store"
    HOST = "https://gitlab.corp.example"
    NEW_ISSUE_IID = 101
    SESSION_ID = 501
    MERGE_REQUEST = {
      id: "gid://gitlab/MergeRequest/7007", iid: 7, title: "Add a date filter to the order list", state: "opened",
      sourceBranch: "#{NEW_ISSUE_IID}-order-date-filter", targetBranch: "main",
      webUrl: "#{HOST}/#{PROJECT}/-/merge_requests/7", author: { id: "gid://gitlab/User/42", username: "duo-developer" }
    }.freeze
    MERGE_REQUEST_DETAILS = {
      description: "The order list filters by start and end date.\n\nCloses ##{NEW_ISSUE_IID}",
      createdAt: "2026-10-30T09:40:00Z", diffStatsSummary: { additions: 42, deletions: 5, fileCount: 3 }
    }.freeze
    OPEN_ISSUES = [
      { iid: 98, title: "Shipping fee rounds wrong in the cart", createdAt: "2026-10-27T08:12:00Z" },
      { iid: 99, title: "Date filter for the order list", createdAt: "2026-10-29T15:03:00Z" }
    ].freeze

    def server
      @server = FakeMCP.new
      work_items
      duo
      merge_requests
      @server
    end

    private
      def work_items
        @server.tool("list_work_items", "Lists work items (issues, epics, tasks) in a project or group. Give exactly one of url, project_id or group_id.",
          scope.merge(state: enum("opened, closed or all", "all"), search: :string, sort: :string, first: :integer), title: "List work items", read_only: true,
          optional: %i[ url project_id group_id state search sort first ]) do |args|
          json(work_items: args["state"] == "closed" ? [] : OPEN_ISSUES.map { work_item(**it) }, pageInfo: page_info)
        end
        @server.tool("get_work_item", "Reads a work item in detail.", scope.merge(work_item_iid: :integer), title: "Read work item", read_only: true,
          optional: %i[ url project_id group_id ]) do |args|
          json(work_item(**issue(args["work_item_iid"])).merge(description: "", labels: []))
        end
        @server.tool("save_work_item", "Creates a work item, or updates the existing one when work_item_iid is given. Give exactly one of url, project_id or group_id.",
          scope.merge(work_item_iid: :integer, title: :string, type_name: enum("Issue, Task, Epic", "Issue"), description: :string, labels: { type: "array", items: { type: "string" } }, state: enum("opened or closed")),
          title: "Save work item", destructive: false, optional: %i[ url project_id group_id work_item_iid title type_name description labels state ]) do |args|
          saved = issue(args["work_item_iid"] || NEW_ISSUE_IID)
          json(work_item(**saved, title: args["title"] || saved[:title], type: args["type_name"] || "Issue").merge(state: args["state"] || "opened", description: args["description"].to_s, labels: Array(args["labels"])))
        end
        @server.tool("save_note", "Adds a comment to a work item or merge request.",
          scope.merge(work_item_iid: :integer, merge_request_iid: :integer, method: enum("create_note, reply_discussion or resolve_discussion", "create_note"), body: :string, internal: :boolean),
          title: "Write comment", destructive: false, optional: %i[ url project_id group_id work_item_iid merge_request_iid method internal ]) do |args|
          on = args["merge_request_iid"] ? "merge_requests/#{args["merge_request_iid"]}" : "issues/#{args["work_item_iid"]}"
          id = 31_000 + @server.calls.size
          json(id: "gid://gitlab/Note/#{id}", body: args["body"], internal: args["internal"] == true, url: "#{HOST}/#{PROJECT}/-/#{on}#note_#{id}")
        end
      end

      def duo
        @server.tool("list_duo_agents_and_flows", "Lists the Duo agents and flows that can be started in the project.",
          { project_id: :string, item_type: enum("agent, flow or third_party_flow"), first: :integer }, title: "List Duo agents", read_only: true, optional: %i[ item_type first ]) do |args|
          items = [
            { name: "Developer", item_type: "flow", workflow_definition: "developer", can_start_session: true, description: "Takes an issue, opens a branch, writes the code and opens a merge request." },
            { name: "Claude Code Agent", item_type: "third_party_flow", ai_catalog_item_consumer_id: 12, can_start_session: true, description: "External coding agent." }
          ]
          json(items: args["item_type"] ? items.select { it[:item_type] == args["item_type"] } : items, pageInfo: page_info)
        end
        @server.tool("start_duo_session", "Starts a Duo session with a goal. Give one of url or project_id, and at most one of flow, agent or ai_catalog_item_consumer_id.",
          { url: :string, project_id: :string, goal: :string, flow: :string, agent: :string, ai_catalog_item_consumer_id: :integer },
          title: "Start Duo session", destructive: false, optional: %i[ url project_id flow agent ai_catalog_item_consumer_id ]) do |args|
          json(workflow_id: SESSION_ID, status: "created", goal: args["goal"], web_url: session_url, poll_after_seconds: 30)
        end
        @server.tool("get_duo_session", "Reads the status of a Duo session.", { workflow_id: :integer }, title: "Read Duo session", read_only: true) do |args|
          json(session(args["workflow_id"], finished: @server.calls.count { it[:name] == "get_duo_session" } > 1))
        end
        @server.tool("list_duo_sessions", "Lists the Duo sessions in the project.", { url: :string, project_id: :string, status_group: :string, first: :integer },
          title: "List Duo sessions", read_only: true, optional: %i[ url project_id status_group first ]) do |_args|
          json(sessions: session_started? ? [ session(SESSION_ID, finished: false).except(:created_merge_requests) ] : [], pageInfo: page_info)
        end
        @server.tool("send_duo_session_input", "Approves a Duo session waiting for input, or sends it a message.",
          { workflow_id: :integer, human_approval: :boolean, human_message: :string }, title: "Reply to Duo session", destructive: false, optional: %i[ human_message ]) do |args|
          json(workflow_id: args["workflow_id"], status: "running", poll_after_seconds: 30)
        end
      end

      def merge_requests
        @server.tool("list_merge_requests", "Lists merge requests. Give exactly one of url, project_id or group_id.",
          scope.merge(state: enum("opened, closed, merged, locked or all", "opened"), search: :string, author_username: :string, labels: :string, first: :integer),
          title: "List merge requests", read_only: true, optional: %i[ url project_id group_id state search author_username labels first ]) do |args|
          listed = session_started? && %w[ opened all ].include?(args["state"] || "opened")
          json(nodes: listed ? [ MERGE_REQUEST ] : [], pageInfo: page_info)
        end
        @server.tool("get_merge_request", "Reads a merge request in detail.", { url: :string, project_id: :string, merge_request_iid: :integer, include: { type: "array", items: { type: "string" } } },
          title: "Read merge request", read_only: true, optional: %i[ url project_id include ]) do |args|
          raise FakeMCP::Error, "Merge request not found: !#{args["merge_request_iid"]}" unless session_started? && args["merge_request_iid"].to_i == MERGE_REQUEST[:iid]
          json(MERGE_REQUEST.merge(MERGE_REQUEST_DETAILS))
        end
      end

      def scope
        { url: :string, project_id: :string, group_id: :string }
      end

      def enum(description, default = nil)
        { type: "string", description: [ description, ("default #{default}" if default) ].compact.join("; ") }
      end

      def page_info
        { hasNextPage: false, endCursor: nil }
      end

      def session_started?
        @server.calls.any? { it[:name] == "start_duo_session" }
      end

      def issue(iid)
        OPEN_ISSUES.detect { it[:iid] == iid.to_i } || { iid: iid.to_i, title: saved_title || "Date filter for the order list", createdAt: "2026-10-30T09:12:00Z" }
      end

      def saved_title
        @server.calls.reverse.detect { it[:name] == "save_work_item" }&.dig(:arguments, "title")
      end

      def work_item(iid:, title:, createdAt:, type: "Issue")
        { id: "gid://gitlab/WorkItem/#{9000 + iid}", iid:, title:, state: "opened", webUrl: "#{HOST}/#{PROJECT}/-/issues/#{iid}", reference: "#{PROJECT}##{iid}",
          createdAt:, updatedAt: createdAt, workItemType: { id: "gid://gitlab/WorkItems::Type/1", name: type } }
      end

      def session(id, finished:)
        {
          workflow_id: id.to_i, status: finished ? "finished" : "running", goal: "Development for issue ##{NEW_ISSUE_IID}", flow: "developer", web_url: session_url,
          created_merge_requests: finished ? [ MERGE_REQUEST.slice(:iid, :title, :webUrl) ] : [],
          created_work_items: [], created_notes: [], poll_after_seconds: finished ? nil : 30
        }.compact
      end

      def session_url
        "#{HOST}/#{PROJECT}/-/automate/agent-sessions/#{SESSION_ID}"
      end

      def json(data)
        JSON.pretty_generate(data)
      end
  end

  private
    def respond_to_message(message)
      case message["method"]
      when "initialize"
        result message, protocolVersion: "2025-06-18", capabilities: { tools: {} }, serverInfo: { name: "foreman", version: "1.0" }
      when "tools/list"
        result message, tools: @tools.values.map { tool_definition(it) }
      when "tools/call"
        call_tool(message)
      when "ping"
        result message
      else
        error message, code: -32601, text: "Method not found"
      end
    end

    def call_tool(message)
      params = message["params"]
      questions = @questions[params["name"]]

      if questions && params["inputResponses"].nil?
        requests = questions.transform_values { { method: "elicitation/create", params: it } }
        result message, resultType: "input_required", inputRequests: requests, requestState: "asked"
      else
        @responses = params["inputResponses"]
        run_tool(message, params["name"], params["arguments"] || {})
      end
    end

    def run_tool(message, name, arguments)
      if @tools.key?(name)
        result message, content: Array(call(name, arguments)).map { it.is_a?(String) ? { type: "text", text: it } : it }, isError: false
      else
        error message, code: -32602, text: "Unknown tool: #{name}"
      end
    rescue Error => failure
      result message, content: [ { type: "text", text: failure.message } ], isError: true
    end

    def tool_definition(tool)
      {
        name: tool.name,
        title: tool.title,
        description: tool.description,
        inputSchema: {
          type: "object",
          properties: tool.parameters.transform_values { it.is_a?(Hash) ? it : { type: it.to_s } },
          required: tool.parameters.keys.map(&:to_s) - tool.optional
        },
        annotations: { readOnlyHint: tool.read_only, destructiveHint: tool.destructive }.compact
      }.compact
    end

    def error(message, code:, text:)
      { "jsonrpc" => "2.0", "id" => message["id"], "error" => { "code" => code, "message" => text } }
    end

    def result(message, **payload)
      JSON.parse(JSON.generate({ jsonrpc: "2.0", id: message["id"], result: payload }))
    end
end
