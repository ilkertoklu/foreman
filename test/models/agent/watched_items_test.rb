require "test_helper"

class Agent::WatchedItemsTest < ActiveSupport::TestCase
  test "a GitLab merge request list is keyed by the global id, so an edit isn't a new item" do
    page = { "hasNextPage" => false, "endCursor" => "abc" }
    first = items_in("nodes" => [ merge_request(7, title: "Login fix"), merge_request(8) ], "pageInfo" => page)
    assert_equal [ "id:gid://gitlab/MergeRequest/107", "id:gid://gitlab/MergeRequest/108" ], first.map(&:key)
    assert_match "Login fix", first.first.text

    again = items_in("nodes" => [ merge_request(9), merge_request(7, title: "Login fix (rebased)"), merge_request(8) ], "pageInfo" => page.merge("endCursor" => "def"))
    assert_equal [ "id:gid://gitlab/MergeRequest/109" ], again.map(&:key) - first.map(&:key)
  end

  test "work items come under their own key, after the page info" do
    items = items_in("pageInfo" => { "hasNextPage" => false, "endCursor" => nil },
      "work_items" => [ { "id" => "gid://gitlab/WorkItem/501", "iid" => "101", "title" => "Invoice PDF", "webUrl" => "https://gitlab.com/acme/app/-/work_items/101", "updatedAt" => "2026-10-30T09:00:00Z" } ])

    assert_equal [ "id:gid://gitlab/WorkItem/501" ], items.map(&:key)
  end

  test "an iid tells items apart only when nothing better does, since iids repeat across projects" do
    assert_equal [ "iid:7", "iid:8" ], items_in([ { "iid" => 7, "title" => "A" }, { "iid" => 8, "title" => "B" } ]).map(&:key)

    two_projects = items_in([ { "iid" => 7, "webUrl" => "https://gitlab.com/acme/app/-/merge_requests/7" }, { "iid" => 7, "webUrl" => "https://gitlab.com/acme/site/-/merge_requests/7" } ])
    assert_equal 2, two_projects.size
    assert two_projects.map(&:key).all? { it.start_with?("webUrl:") }
  end

  test "an empty list has nothing to watch" do
    assert_empty items_in("nodes" => [], "pageInfo" => { "hasNextPage" => false, "endCursor" => nil })
    assert_empty items_in("items" => [], "metadata" => { "count" => 0, "has_more" => false })
    assert_empty items_in([])
  end

  test "a GraphQL answer passed through whole still gives its nodes" do
    items = items_in("data" => { "project" => { "id" => "gid://gitlab/Project/1", "mergeRequests" => { "pageInfo" => { "hasNextPage" => false }, "nodes" => [ merge_request(7) ] } } })

    assert_equal [ "id:gid://gitlab/MergeRequest/107" ], items.map(&:key)
  end

  test "a JSON text without structured content is read the same way" do
    json = { "nodes" => [ merge_request(7) ] }.to_json
    items = Agent::WatchedItems.new(RubyLLM::MCP::Result.new("content" => [ { "type" => "text", "text" => json } ])).to_a

    assert_equal [ "id:gid://gitlab/MergeRequest/107" ], items.map(&:key)
  end

  private
    def merge_request(iid, title: "MR #{iid}")
      { "id" => "gid://gitlab/MergeRequest/#{100 + iid}", "iid" => iid.to_s, "title" => title, "state" => "opened",
        "webUrl" => "https://gitlab.com/acme/app/-/merge_requests/#{iid}", "sourceBranch" => "feature-#{iid}", "targetBranch" => "main",
        "author" => { "id" => "gid://gitlab/User/3", "username" => "amy" } }
    end

    def items_in(data)
      Agent::WatchedItems.new(RubyLLM::MCP::Result.new("content" => [ { "type" => "text", "text" => data.to_json } ], "structuredContent" => data)).to_a
    end
end
