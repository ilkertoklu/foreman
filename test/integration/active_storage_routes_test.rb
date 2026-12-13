require "test_helper"

class ActiveStorageRoutesTest < ActionDispatch::IntegrationTest
  test "Active Storage's own routes are off; files go through the chat's access check" do
    post "/rails/active_storage/direct_uploads", params: { blob: { filename: "x.txt", byte_size: 1, checksum: "x", content_type: "text/plain" } }

    assert_response :not_found
    assert_not Rails.application.routes.named_routes.key?(:rails_direct_uploads)
  end
end
