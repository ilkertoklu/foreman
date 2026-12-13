require "test_helper"

class PrefetchingTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "no file is made or sent for a link fetched ahead on hover" do
    chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))

    [ chat_attachment_path(chat, 0), document_template_path(0) ].each do |path|
      assert_prefetch_refused path, "X-Sec-Purpose" => "prefetch"
      assert_prefetch_refused path, "Sec-Purpose" => "prefetch;prerender"
    end
  end

  test "a page is still fetched ahead, and a file sent when the link is followed" do
    get agents_path, headers: { "X-Sec-Purpose" => "prefetch" }
    assert_response :success

    template = DocumentTemplate.upload(users(:amy_acme), office_upload(:excel, filename: "Table.xlsx"))
    get document_template_path(template)
    assert_response :success
    assert_equal FileText::EXCEL, response.media_type
  end

  private
    def assert_prefetch_refused(path, headers)
      get path, headers: headers

      assert_response :too_early, path
      assert_equal "text/plain", response.media_type, path
      assert_empty response.body, path
    end
end
